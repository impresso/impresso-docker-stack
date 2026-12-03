local jwt = require "staff_jwt"

local session_path = "/int/logs/session"
local ui_path = "/int/logs/select/vmui"
local signing_in = ngx.var.uri == session_path
local cookie_name = "impresso_victorialogs_jwt"

local function set_session(token, max_age)
  ngx.header["Set-Cookie"] = cookie_name .. "=" .. token
    .. "; Path=/int/logs/select/; Max-Age=" .. max_age
    .. "; Secure; HttpOnly; SameSite=Strict"
end

local function deny(status)
  if signing_in then
    set_session("", 0)
  elseif status == ngx.HTTP_UNAUTHORIZED and ngx.req.get_method() == "GET"
      and (ngx.var.uri == ui_path or ngx.var.uri == ui_path .. "/")
      and (ngx.var.http_accept or ""):find("text/html", 1, true) then
    return ngx.redirect("/int/logs/", ngx.HTTP_MOVED_TEMPORARILY)
  end
  return ngx.exit(status)
end

local token
if signing_in then
  if ngx.req.get_method() ~= "POST" then
    ngx.header["Allow"] = "POST"
    return ngx.exit(ngx.HTTP_NOT_ALLOWED)
  end
  local origin = ngx.var.http_origin or ""
  local host = ngx.var.http_host
  local fetch_site = ngx.var.http_sec_fetch_site
  local https = origin:sub(1, 8) == "https://"
  local local_http = ngx.re.find(origin, [[\Ahttp://(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]+)?\z]], "jo")
  -- Fetch Metadata reflects the browser's origin even when a TLS proxy rewrites Host.
  if not (https or local_http) or (fetch_site and fetch_site ~= "same-origin")
      or (not fetch_site and (not host or origin ~= (https and "https://" or "http://") .. host)) then
    return ngx.exit(ngx.HTTP_FORBIDDEN)
  end
  token = (ngx.var.http_authorization or ""):match("^[Bb]earer +([^ ]+)$")
else
  token = ngx.var["cookie_" .. cookie_name]
end

local claims, status = jwt.verify(token)
if not claims then
  return deny(status)
end
if claims.isStaff ~= true then
  return deny(ngx.HTTP_FORBIDDEN)
end

if signing_in then
  set_session(token, math.min(900, math.floor(claims.exp - ngx.time())))
  return ngx.exit(ngx.HTTP_NO_CONTENT)
end
