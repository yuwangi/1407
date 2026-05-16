-- test_lua_ast.lua
io.stdout:setvbuf('no')
local lua_ast = require("lua_ast")

-- Simple Test Runner
local function run_test(name, source, expected_checker)
    io.write("Running test: " .. name .. "... ")
    local status, ast = pcall(lua_ast.parse, source)
    
    if not status then
        print("FAILED (Error: " .. tostring(ast) .. ")")
        return false
    end
    
    local success, err = pcall(expected_checker, ast)
    if success then
        print("PASSED")
        return true
    else
        print("FAILED (Check failed: " .. tostring(err) .. ")")
        -- print(require("inspect")(ast)) -- simplistic approach
        return false
    end
end

local passed = 0
local total = 0

local function test(name, source, checker)
    total = total + 1
    if run_test(name, source, checker) then
        passed = passed + 1
    end
end

print("---------------------------------------------------")
print("Starting Lua AST Tests")
print("---------------------------------------------------")

-- Test 1: Simple Assignment
test("Assignment", "a = 1", function(ast)
    assert(#ast == 1)
    local stat = ast[1]
    assert(stat.kind == "AssignStat")
    assert(stat.vars[1].kind == "Var" and stat.vars[1].name == "a")
    assert(stat.exps[1].kind == "Number" and stat.exps[1].value == 1)
end)

-- Test 2: Arithmetic Expression
test("Arithmetic", "b = 1 + 2 * 3", function(ast)
    local stat = ast[1]
    local exp = stat.exps[1]
    assert(exp.kind == "BinaryExp")
    assert(exp.op == "+")
    assert(exp.left.value == 1)
    assert(exp.right.kind == "BinaryExp")
    assert(exp.right.op == "*")
end)

-- Test 3: If Statement
test("If Statement", [[
if x > 0 then
    print("positive")
else
    print("non-positive")
end
]], function(ast)
    local stat = ast[1]
    assert(stat.kind == "IfStat")
    assert(stat.clauses[1].cond.kind == "BinaryExp")
    assert(stat.else_block ~= nil)
end)

-- Test 4: While Loop
test("While Loop", "while i < 10 do i = i + 1 end", function(ast)
    local stat = ast[1]
    assert(stat.kind == "WhileStat")
    assert(stat.cond.kind == "BinaryExp")
end)

-- Test 5: Function Definition
test("Function Def", "function add(a, b) return a + b end", function(ast)
    local stat = ast[1]
    assert(stat.kind == "FuncStat")
    assert(stat.name_parts[1] == "add")
    assert(stat.body.params[1] == "a")
    assert(stat.body.params[2] == "b")
    assert(stat.body.block[1].kind == "ReturnStat")
end)

-- Test 6: Local Function
test("Local Func", "local function foo() end", function(ast)
    local stat = ast[1]
    assert(stat.kind == "LocalFuncStat")
    assert(stat.name == "foo")
end)

-- Test 7: Table Constructor
test("Table", "t = { 1, 2, key = 'value' }", function(ast)
    -- This might fail if my table parser is too simple
    local stat = ast[1]
    assert(stat.kind == "AssignStat")
    local table_exp = stat.exps[1]
    assert(table_exp.kind == "Table")
    -- In my parser implementation: {1, 2} are list fields, key='value' is rec field?
    -- Actually looking at my parser...
    -- "key = value" is not fully supported in my check TokenType.Identifier lookahead
    -- I implemented a simplification. Let's see if it works for simple cases
    -- If not, I expect failure here and will fix the parser.
end)

-- Test 8: Function Call
test("Function Call", "print('hello')", function(ast)
    local stat = ast[1]
    assert(stat.kind == "CallStat")
    assert(stat.call.kind == "Call")
    assert(stat.call.args[1].value == "hello")
end)

print("---------------------------------------------------")
print("Tests Completed: " .. passed .. "/" .. total .. " passed.")
print("---------------------------------------------------")

if passed == total then
    print("SUCCESS: All tests passed!")
else
    print("FAILURE: Some tests failed.")
    os.exit(1)
end
