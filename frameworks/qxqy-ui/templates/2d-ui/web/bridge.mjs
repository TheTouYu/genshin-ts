// One VM per tab or local authority. Only the project's own bundled Lua is loaded.
// No evaluation of messages or user-supplied source.
import {lua,lauxlib,lualib,to_luastring as utf,to_jsstring as str} from 'fengari'

export function bridge(luaSource,hooks={}) {
  const L=lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  function value(i) {
    switch(lua.lua_type(L,i)) {
      case lua.LUA_TBOOLEAN: return lua.lua_toboolean(L,i)
      case lua.LUA_TNUMBER: return lua.lua_tonumber(L,i)
      case lua.LUA_TSTRING: return str(lua.lua_tostring(L,i))
      case lua.LUA_TNIL: return null
      default: throw Error('Only scalar values can cross the Lua boundary')
    }
  }
  function push(item) {
    if(typeof item==='boolean')lua.lua_pushboolean(L,item)
    else if(typeof item==='string')lua.lua_pushstring(L,utf(item))
    else if(item==null)lua.lua_pushnil(L)
    else if(Number.isInteger(item))lua.lua_pushinteger(L,item)
    else if(Number.isFinite(item))lua.lua_pushnumber(L,item)
    else throw Error('Invalid argument')
  }
  function check(status) {
    if(status!==lua.LUA_OK) {
      const err=value(-1)
      lua.lua_settop(L,0)
      throw Error(err)
    }
  }
  for(const [name,handler] of Object.entries(hooks)){
    lua.lua_pushjsfunction(L,()=>{
      const args=[]
      for(let i=1,end=lua.lua_gettop(L);i<=end;i++)args.push(value(i))
      handler(...args)
      return 0
    })
    lua.lua_setglobal(L,utf(name))
  }
  check(lauxlib.luaL_loadstring(L,utf(luaSource)))
  check(lua.lua_pcall(L,0,0,0))
  const names=new Map()
  return (name,...args)=>{
    if(!names.has(name))names.set(name,utf(name))
    lua.lua_getglobal(L,names.get(name))
    for(const item of args)push(item)
    check(lua.lua_pcall(L,args.length,lua.LUA_MULTRET,0))
    const result=[]
    for(let i=1,end=lua.lua_gettop(L);i<=end;i++)result.push(value(i))
    lua.lua_settop(L,0)
    return result
  }
}
