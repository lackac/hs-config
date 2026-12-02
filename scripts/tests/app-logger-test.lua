-- luacheck: globals _cli
-- hs "$PWD/scripts/tests/app-logger-test.lua" "$PWD/mod/app_logger.lua" /path/to/new/scratch.db
local args = _cli.args
local source, path = args[#args - 1], args[#args]
assert(path and not hs.fs.attributes(path), "Expected a new scratch database path")

local function noop() end
local function returns(value)
  return function()
    return value
  end
end

local sample, insertError
local app = { name = returns("Test App"), bundleID = returns("test.app") }
local win = { application = returns(app) }
local modules = {
  ["ext.window"] = { windowMetadata = returns("Test Window") },
  ["ext.utils"] = { ensureParentDirectory = returns(true) },
  config = { appLogger = { path = path } },
  ["mod.app_logger_rex"] = {},
}
local log = {
  e = function(message)
    insertError = message:match("^[^\n]+")
  end,
  w = noop,
}
local env = setmetatable({
  require = function(name)
    return assert(modules[name], name)
  end,
  hs = {
    sqlite3 = hs.sqlite3,
    logger = { new = returns(log) },
    notify = { new = returns({ send = noop }) },
    watchable = { watch = noop },
    timer = {
      doEvery = function(_, callback)
        sample = callback
        return { stop = noop }
      end,
    },
    mouse = { getButtons = returns({}) },
    window = { focusedWindow = returns(win) },
  },
}, { __index = _G })
local logger = assert(loadfile(source, "t", env))()

logger.start()
local reader = assert(hs.sqlite3.open(path))
assert(reader:exec("PRAGMA query_only = ON; BEGIN; SELECT count(*) FROM log") == hs.sqlite3.OK, reader:errmsg())
sample()
reader:close()
local count = logger.cache.db:prepare("SELECT count(*) FROM log")
assert(count:step() == hs.sqlite3.ROW)
local rows = count:get_value(0)
count:finalize()
logger.stop()

assert(rows == 1, insertError or "App Logger dropped the sample during a read transaction")
return "App Logger: logged a sample while a read transaction was open"
