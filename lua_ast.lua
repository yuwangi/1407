-- lua_ast.lua
-- A simple Lua AST parser module

local M = {}

-- Utility functions
local function printable_char(c)
    return string.match(c, "[%w%p%s]")
end

-- TokenType enum
local TokenType = {
    Keyword = "Keyword",
    Identifier = "Identifier",
    String = "String",
    Number = "Number",
    Symbol = "Symbol",
    EOF = "EOF"
}

-- Keywords
local keywords = {
    ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
    ["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
    ["function"] = true, ["if"] = true, ["in"] = true, ["local"] = true,
    ["nil"] = true, ["not"] = true, ["or"] = true, ["repeat"] = true,
    ["return"] = true, ["then"] = true, ["true"] = true, ["until"] = true,
    ["while"] = true
}

-- Lexer
local Lexer = {}
Lexer.__index = Lexer

function Lexer.new(source)
    local self = setmetatable({}, Lexer)
    self.source = source
    self.pos = 1
    self.len = #source
    return self
end

function Lexer:peek()
    if self.pos > self.len then return nil end
    return string.sub(self.source, self.pos, self.pos)
end

function Lexer:next()
    if self.pos > self.len then return nil end
    local c = string.sub(self.source, self.pos, self.pos)
    self.pos = self.pos + 1
    return c
end

function Lexer:skip_whitespace()
    while true do
        local c = self:peek()
        if not c then break end
        if c == '-' and string.sub(self.source, self.pos + 1, self.pos + 1) == '-' then
            -- comment
            self:next() -- -
            self:next() -- -
             if string.sub(self.source, self.pos, self.pos + 1) == '[[' then
                 -- long comment (simplification: just skip to end for now or single line)
                 -- For strict partial implementation, let's treat all comments as single line for simplicity unless requested otherwise
                 while self:peek() and self:peek() ~= '\n' do self:next() end
             else
                 while self:peek() and self:peek() ~= '\n' do self:next() end
             end
        elseif string.match(c, "%s") then
            self:next()
        else
            break
        end
    end
end

function Lexer:read_string(quote)
    self:next() -- skip quote
    local start_pos = self.pos
    local result = ""
    while true do
        local c = self:next()
        if not c then error("Unfinished string") end
        if c == quote then
            break -- end of string
        elseif c == '\\' then
            c = self:next()
            -- simple escape handling
            result = result .. c
        else
            result = result .. c
        end
    end
    return result
end

function Lexer:read_number()
    local start_pos = self.pos
    while true do
        local c = self:peek()
        if c and (string.match(c, "[%w%.]")) then -- crude number matching
            self:next()
        else
            break
        end
    end
    return tonumber(string.sub(self.source, start_pos, self.pos - 1))
end

function Lexer:read_identifier()
    local start_pos = self.pos
    while true do
        local c = self:peek()
        if c and (string.match(c, "[%w_]")) then
            self:next()
        else
            break
        end
    end
    return string.sub(self.source, start_pos, self.pos - 1)
end

function Lexer:get_next_token()
    self:skip_whitespace()
    local c = self:peek()
    if not c then return { type = TokenType.EOF } end

    if string.match(c, "[%a_]") then
        local ident = self:read_identifier()
        if keywords[ident] then
            return { type = TokenType.Keyword, value = ident }
        else
            return { type = TokenType.Identifier, value = ident }
        end
    elseif string.match(c, "%d") then
        return { type = TokenType.Number, value = self:read_number() }
    elseif c == '"' or c == "'" then
        return { type = TokenType.String, value = self:read_string(c) }
    else
        -- Symbols, possibly multi-char like ==, <=, >=, ~=, ..
        local c1 = self:next()
        local c2 = self:peek()
        local sym = c1
        if c2 then
            local two = c1 .. c2
            if two == "==" or two == "<=" or two == ">=" or two == "~=" or two == ".." then
                self:next()
                sym = two
            end
        end
        return { type = TokenType.Symbol, value = sym }
    end
end

-- Parser
local Parser = {}
Parser.__index = Parser

function Parser.new(source)
    local self = setmetatable({}, Parser)
    self.lexer = Lexer.new(source)
    self.current_token = self.lexer:get_next_token()
    return self
end

function Parser:eat(type, value)
    local t = self.current_token
    if self.current_token.type == type and (not value or self.current_token.value == value) then
        self.current_token = self.lexer:get_next_token()
        return t
    else
        error("Unexpected token: " .. tostring(self.current_token.type) .. " " .. tostring(self.current_token.value) .. ", expected " .. tostring(type) .. " " .. tostring(value))
    end
end

function Parser:check(type, value)
    return self.current_token.type == type and (not value or self.current_token.value == value)
end

function Parser:parse_block()
    local fast_check = 0 
    local stats = {}
    while not self:check(TokenType.EOF) and 
          not self:check(TokenType.Keyword, "end") and 
          not self:check(TokenType.Keyword, "else") and 
          not self:check(TokenType.Keyword, "elseif") and 
          not self:check(TokenType.Keyword, "until") do
        
        table.insert(stats, self:parse_stat())
        if self:check(TokenType.Symbol, ";") then self:eat(TokenType.Symbol, ";") end
        
        -- Safe guard for loops in dev
        fast_check = fast_check + 1
        if fast_check > 100000 then error("Infinite loop in parse_block") end
    end
    return stats
end

function Parser:parse_stat()
    if self:check(TokenType.Keyword, "if") then
        return self:parse_if()
    elseif self:check(TokenType.Keyword, "while") then
        return self:parse_while()
    elseif self:check(TokenType.Keyword, "repeat") then
        return self:parse_repeat()
    elseif self:check(TokenType.Keyword, "do") then
        self:eat(TokenType.Keyword, "do")
        local block = self:parse_block()
        self:eat(TokenType.Keyword, "end")
        return { kind = "DoStat", block = block }
    elseif self:check(TokenType.Keyword, "function") then 
        -- Global function definition
        -- function funcName(...) end
        return self:parse_function_def(false) 
    elseif self:check(TokenType.Keyword, "local") then
        self:eat(TokenType.Keyword, "local")
        if self:check(TokenType.Keyword, "function") then
            return self:parse_function_def(true)
        else
            return self:parse_local_decl()
        end
    elseif self:check(TokenType.Keyword, "return") then
        self:eat(TokenType.Keyword, "return")
        local exps = {}
        if not self:check(TokenType.Keyword, "end") and not self:check(TokenType.EOF) then
             exps = self:parse_exp_list()
        end
        return { kind = "ReturnStat", exps = exps }
    elseif self:check(TokenType.Keyword, "break") then
        self:eat(TokenType.Keyword, "break")
        return { kind = "BreakStat" }
    elseif self:check(TokenType.Keyword, "for") then
        return self:parse_for()
    else
        -- expression statement or assignment
        local primary = self:parse_prefix_exp()
        if self:check(TokenType.Symbol, "=") or self:check(TokenType.Symbol, ",") then
            return self:parse_assignment(primary)
        else
            return { kind = "CallStat", call = primary }
        end
    end
end

function Parser:parse_if()
    self:eat(TokenType.Keyword, "if")
    local cond = self:parse_exp()
    self:eat(TokenType.Keyword, "then")
    local then_block = self:parse_block()
    local else_block = nil
    
    -- Handle elseif/else structure simplistically as nested ifs or just blocks
    -- For standard AST, we often put elseifs in a list or recursive ElseIf nodes
    if self:check(TokenType.Keyword, "else") then
        self:eat(TokenType.Keyword, "else")
        else_block = self:parse_block()
    elseif self:check(TokenType.Keyword, "elseif") then
        -- Recursively parse elseif as a new if statement in the else block
        -- This is a common AST desugaring
        -- OR we can handle it explicitly. Let's do recursive for simplicity of AST structure
        local elseif_stat = self:parse_if() -- recursive call won't work perfectly because of 'end' matching 
        -- Actually, standard Lua grammar: elseif exp then block ...
        -- Let's construct a synthetic ElseIf node or nested If
        -- Better: Just recurse parse_if but be careful about 'end'
        -- Wait, 'parse_if' expects 'if', here we have 'elseif'.
        
        -- Correct approach for maintaining flat structure or recursively:
        -- Let's make it a list of {cond, block} pairs
        -- For this simple parser: treat elseif as start of new If within else
        -- But wait, that's not exactly right because there is only one "end"
        
        -- Let's stick to a simpler "if" AST node: { cond, then_block, else_block }
    end
    
    -- Proper elseif handling requires a slightly different loop or recursion without consuming 'end' prematurely
    -- Refined approach:
    -- if ... then ... {elseif ... then ...} [else ...] end
    -- We can model this as a list of clauses
    
    -- But since I already started with simple if:
    -- Let's re-do parse_if to handle elseifs properly
    -- Restart logic for this node types
    -- Structure: { kind="IfStat", clauses={ {cond, block}, {cond, block}... }, else_block=... }
    
    -- Since the previous lines already consumed "if" and "then"
    -- Let's fix up the node structure
    local clauses = { { cond = cond, block = then_block } }
    
    while self:check(TokenType.Keyword, "elseif") do
        self:eat(TokenType.Keyword, "elseif")
        local ei_cond = self:parse_exp()
        self:eat(TokenType.Keyword, "then")
        local ei_block = self:parse_block()
        table.insert(clauses, { cond = ei_cond, block = ei_block })
    end
    
    if self:check(TokenType.Keyword, "else") then
        self:eat(TokenType.Keyword, "else")
        else_block = self:parse_block()
    end
    
    self:eat(TokenType.Keyword, "end")
    
    return { kind = "IfStat", clauses = clauses, else_block = else_block }
end

function Parser:parse_while()
    self:eat(TokenType.Keyword, "while")
    local cond = self:parse_exp()
    self:eat(TokenType.Keyword, "do")
    local block = self:parse_block()
    self:eat(TokenType.Keyword, "end")
    return { kind = "WhileStat", cond = cond, block = block }
end

function Parser:parse_repeat()
    self:eat(TokenType.Keyword, "repeat")
    local block = self:parse_block()
    self:eat(TokenType.Keyword, "until")
    local cond = self:parse_exp()
    return { kind = "RepeatStat", block = block, cond = cond }
end

function Parser:parse_for()
    self:eat(TokenType.Keyword, "for")
    local var = self:eat(TokenType.Identifier).value
    if self:check(TokenType.Symbol, "=") then
        -- Numeric for
        self:eat(TokenType.Symbol, "=")
        local start_exp = self:parse_exp()
        self:eat(TokenType.Symbol, ",")
        local end_exp = self:parse_exp()
        local step_exp = nil
        if self:check(TokenType.Symbol, ",") then
            self:eat(TokenType.Symbol, ",")
            step_exp = self:parse_exp()
        end
        self:eat(TokenType.Keyword, "do")
        local block = self:parse_block()
        self:eat(TokenType.Keyword, "end")
        return { kind = "NumForStat", var = var, start = start_exp, limit = end_exp, step = step_exp, block = block }
    else
        -- Generic for
        -- var is actually start of name list
        local names = { var }
        while self:check(TokenType.Symbol, ",") do
            self:eat(TokenType.Symbol, ",")
            table.insert(names, self:eat(TokenType.Identifier).value)
        end
        self:eat(TokenType.Keyword, "in")
        local exps = self:parse_exp_list()
        self:eat(TokenType.Keyword, "do")
        local block = self:parse_block()
        self:eat(TokenType.Keyword, "end")
        return { kind = "GenForStat", names = names, exps = exps, block = block }
    end
end

function Parser:parse_local_decl()
    -- already ate 'local'
    local names = {}
    repeat
        table.insert(names, self:eat(TokenType.Identifier).value)
        if self:check(TokenType.Symbol, ",") then
            self:eat(TokenType.Symbol, ",")
        else
            break
        end
    until false
    
    local exps = {}
    if self:check(TokenType.Symbol, "=") then
        self:eat(TokenType.Symbol, "=")
        exps = self:parse_exp_list()
    end
    return { kind = "LocalStat", names = names, exps = exps }
end

function Parser:parse_assignment(first_var)
    local vars = { first_var }
    while self:check(TokenType.Symbol, ",") do
        self:eat(TokenType.Symbol, ",")
        table.insert(vars, self:parse_prefix_exp())
    end
    self:eat(TokenType.Symbol, "=")
    local exps = self:parse_exp_list()
    return { kind = "AssignStat", vars = vars, exps = exps }
end

function Parser:parse_function_def(is_local)
    self:eat(TokenType.Keyword, "function")
    if is_local then
        -- local function Name ...
        -- consumed 'local' (caller), 'function' (here)
        local name = self:eat(TokenType.Identifier).value
        local body = self:parse_func_body()
        return { kind = "LocalFuncStat", name = name, body = body }
    else
        -- function funcName ...
        -- consumed 'function' (here)
        -- funcname can be Name { . Name } [ : Name ]
        local name_parts = {}
        table.insert(name_parts, self:eat(TokenType.Identifier).value)
        while self:check(TokenType.Symbol, ".") do
            self:eat(TokenType.Symbol, ".")
            table.insert(name_parts, self:eat(TokenType.Identifier).value)
        end
        local is_method = false
        if self:check(TokenType.Symbol, ":") then
            self:eat(TokenType.Symbol, ":")
            table.insert(name_parts, self:eat(TokenType.Identifier).value)
            is_method = true
        end
        local body = self:parse_func_body()
        return { kind = "FuncStat", name_parts = name_parts, is_method = is_method, body = body }
    end
end

function Parser:parse_func_body()
    self:eat(TokenType.Symbol, "(")
    local params = {}
    if not self:check(TokenType.Symbol, ")") then
       -- parlist
       repeat
           if self:check(TokenType.Symbol, "...") then
               table.insert(params, "...")
               self:eat(TokenType.Symbol, "...")
               break -- vararg must be last
           else
               table.insert(params, self:eat(TokenType.Identifier).value)
           end
           if self:check(TokenType.Symbol, ",") then
               self:eat(TokenType.Symbol, ",")
           else
               break
           end
       until false
    end
    self:eat(TokenType.Symbol, ")")
    local block = self:parse_block()
    self:eat(TokenType.Keyword, "end")
    return { kind = "FuncBody", params = params, block = block }
end

function Parser:parse_exp_list()
    local exps = { self:parse_exp() }
    while self:check(TokenType.Symbol, ",") do
        self:eat(TokenType.Symbol, ",")
        table.insert(exps, self:parse_exp())
    end
    return exps
end

function Parser:parse_exp()
    -- Expression parsing with precedence (simplified for this task)
    -- precedence 0
    return self:parse_sub_exp(0)
end

function Parser:get_binop_precedence(op)
    if op == "or" then return 1, 1 end
    if op == "and" then return 2, 2 end
    if op == "<" or op == ">" or op == "<=" or op == ">=" or op == "~=" or op == "==" then return 3, 3 end
    if op == ".." then return 5, 4 end -- right associative
    if op == "+" or op == "-" then return 6, 6 end
    if op == "*" or op == "/" or op == "%" then return 7, 7 end
    if op == "^" then return 10, 9 end -- right associative
    return 0, 0
end

function Parser:parse_sub_exp(limit_prec)
    local unop = self:get_unop()
    local exp
    if unop then
        self:next_token() -- eat unop (simplified) - actually get_unop just checks, need to eat
        -- Wait, implementation detail:
        if unop == "not" or unop == "#" or unop == "-" then
            self:eat(self.current_token.type) 
            local sub = self:parse_sub_exp(8) -- unary precedence
            exp = { kind = "UnaryExp", op = unop, exp = sub }
        end
    else
        exp = self:parse_simple_exp()
    end
    
    while true do
        local op_type = self.current_token.type
        local op_val = self.current_token.value
        if op_type == TokenType.Symbol or op_type == TokenType.Keyword then
            local left_prec, right_prec = self:get_binop_precedence(op_val)
            if left_prec > limit_prec then
                self:eat(op_type)
                local right = self:parse_sub_exp(right_prec)
                exp = { kind = "BinaryExp", op = op_val, left = exp, right = right }
            else
                break
            end
        else
            break
        end
    end
    return exp
end

function Parser:get_unop()
    local t = self.current_token
    if t.value == "not" or t.value == "-" or t.value == "#" then
        return t.value
    end
    return nil
end

function Parser:parse_simple_exp()
    local t = self.current_token
    if t.type == TokenType.Number then
        self:eat(TokenType.Number)
        return { kind = "Number", value = t.value }
    elseif t.type == TokenType.String then
        self:eat(TokenType.String)
        return { kind = "String", value = t.value }
    elseif t.type == TokenType.Keyword then
        if t.value == "nil" then self:eat(TokenType.Keyword); return { kind = "Nil" }
        elseif t.value == "true" then self:eat(TokenType.Keyword); return { kind = "Boolean", value = true }
        elseif t.value == "false" then self:eat(TokenType.Keyword); return { kind = "Boolean", value = false }
        elseif t.value == "function" then
            self:eat(TokenType.Keyword)
            return self:parse_func_body()
        elseif t.value == "{" then
            return self:parse_table_constructor()
        end
    elseif t.type == TokenType.Identifier then
        -- Could be variable or call
        return self:parse_prefix_exp()
    elseif t.type == TokenType.Symbol and t.value == "{" then
         return self:parse_table_constructor()
    elseif t.type == TokenType.Symbol and t.value == "(" then
        self:eat(TokenType.Symbol, "(")
        local exp = self:parse_exp()
        self:eat(TokenType.Symbol, ")")
        return { kind = "ParenExp", exp = exp }
    end
    error("Unexpected expression token: " .. tostring(t.type) .. " " .. tostring(t.value))
end

function Parser:parse_prefix_exp()
    -- prefixexp ::= var | functioncall | ( exp )
    -- var ::= Name | prefixexp [ exp ] | prefixexp . Name
    -- functioncall ::= prefixexp args | prefixexp : Name args
    
    local name = self:eat(TokenType.Identifier).value
    local exp = { kind = "Var", name = name }
    
    while true do
        if self:check(TokenType.Symbol, "[") then
            self:eat(TokenType.Symbol, "[")
            local index = self:parse_exp()
            self:eat(TokenType.Symbol, "]")
            exp = { kind = "Index", table = exp, index = index }
        elseif self:check(TokenType.Symbol, ".") then
            self:eat(TokenType.Symbol, ".")
            local key = self:eat(TokenType.Identifier).value
            exp = { kind = "Index", table = exp, index = { kind = "String", value = key } }
        elseif self:check(TokenType.Symbol, "(") or self:check(TokenType.String) or self:check(TokenType.Symbol, "{") then
            -- Function call
            local args = self:parse_args()
            exp = { kind = "Call", func = exp, args = args }
        elseif self:check(TokenType.Symbol, ":") then
            self:eat(TokenType.Symbol, ":")
            local method = self:eat(TokenType.Identifier).value
            local args = self:parse_args()
            exp = { kind = "MethodCall", obj = exp, method = method, args = args }
        else
            break
        end
    end
    return exp
end

function Parser:parse_args()
    if self:check(TokenType.Symbol, "(") then
        self:eat(TokenType.Symbol, "(")
        local args = {}
        if not self:check(TokenType.Symbol, ")") then
            args = self:parse_exp_list()
        end
        self:eat(TokenType.Symbol, ")")
        return args
    elseif self:check(TokenType.Symbol, "{") then
        local t = self:parse_table_constructor()
        return { t }
    elseif self:check(TokenType.String) then
        local s = self:eat(TokenType.String).value
        return { { kind = "String", value = s } }
    else
        error("Expected function arguments")
    end
end

function Parser:parse_table_constructor()
    self:eat(TokenType.Symbol, "{")
    local fields = {}
    while not self:check(TokenType.Symbol, "}") do
        if self:check(TokenType.Symbol, "[") then
            self:eat(TokenType.Symbol, "[")
            local key = self:parse_exp()
            self:eat(TokenType.Symbol, "]")
            self:eat(TokenType.Symbol, "=")
            local value = self:parse_exp()
            table.insert(fields, { type = "rec", key = key, value = value })
        else
            local val = self:parse_exp()
            if self:check(TokenType.Symbol, "=") then
                if val.kind == "Var" then
                    self:eat(TokenType.Symbol, "=")
                    local value = self:parse_exp()
                    -- key=value sugar: key is string
                    table.insert(fields, { type = "rec", key = { kind = "String", value = val.name }, value = value })
                else
                    error("Expected identifier before '=' in table constructor")
                end
            else
                table.insert(fields, { type = "list", value = val })
            end
        end
        
        if self:check(TokenType.Symbol, ",") or self:check(TokenType.Symbol, ";") then
            self:next_token() -- eat sep
        else
            break
        end
    end
    self:eat(TokenType.Symbol, "}")
    return { kind = "Table", fields = fields }
end

function Parser:next_token()
    self.current_token = self.lexer:get_next_token()
end


M.parse = function(source)
    local parser = Parser.new(source)
    local ast = parser:parse_block()
    return ast
end

return M
