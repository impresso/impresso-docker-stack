local base64 = require "ngx.base64"
local crypto = require "resty.openssl.crypto"
local hmac = require "resty.openssl.hmac"
local json = require "cjson.safe"

local function audience_domain(audience)
  if type(audience) ~= "string" then return nil end
  local parts = ngx.re.match(audience, [[\Ahttps?://(\[[0-9a-f:]+\]|[a-z0-9.-]+)(?::[0-9]+)?(?=[/?#]|\z)]], "ijo")
  return parts and parts[1]:lower()
end

local secret = os.getenv("AUTH_SECRET_IML")
local options
local file = io.open("/usr/local/openresty/nginx/victorialogs-app.json", "r")
if file then
  local config = json.decode(file:read("*a"))
  file:close()
  options = type(config) == "table" and type(config.authentication) == "table"
    and config.authentication.jwtOptions
end

local expected_domain = type(options) == "table" and audience_domain(options.audience)
local expected_issuer = type(options) == "table" and options.issuer or "impresso-v1"

local function allowed_audience(audience)
  local domain = audience_domain(audience)
  return domain ~= nil and (domain == expected_domain or domain == "localhost"
    or domain == "127.0.0.1" or domain == "[::1]")
end

local function valid_audience(audience)
  if type(audience) == "table" then
    for _, value in ipairs(audience) do
      if allowed_audience(value) then return true end
    end
    return false
  end
  return allowed_audience(audience)
end

local function decode(segment)
  local data = base64.decode_base64url(segment)
  return data and json.decode(data)
end

local function verify(token)
  if not token or #token > 3800 then
    return nil, ngx.HTTP_UNAUTHORIZED
  end
  local encoded_header, encoded_claims, encoded_sig = token:match(
    "^([A-Za-z0-9_-]+)%.([A-Za-z0-9_-]+)%.([A-Za-z0-9_-]+)$"
  )
  if not encoded_header then return nil, ngx.HTTP_UNAUTHORIZED end
  if not secret or secret == "" or not expected_domain then
    return nil, ngx.HTTP_SERVICE_UNAVAILABLE
  end

  local header = decode(encoded_header)
  local signature = base64.decode_base64url(encoded_sig)
  if type(header) ~= "table" or header.alg ~= "HS256" or header.crit ~= nil
      or not signature or #signature ~= 32 then
    return nil, ngx.HTTP_UNAUTHORIZED
  end

  local signer = hmac.new(secret, "sha256")
  local expected = signer and signer:final(encoded_header .. "." .. encoded_claims)
  if not expected then return nil, ngx.HTTP_SERVICE_UNAVAILABLE end
  if crypto.memcmp(signature, expected, 32) ~= 0 then return nil, ngx.HTTP_UNAUTHORIZED end

  local claims = decode(encoded_claims)
  local now = ngx.time()
  if type(claims) ~= "table" or claims.iss ~= expected_issuer
      or type(claims.exp) ~= "number" or not (claims.exp > now and claims.exp < math.huge)
      or (claims.nbf ~= nil and (type(claims.nbf) ~= "number" or not (claims.nbf > -math.huge and claims.nbf <= now)))
      or not valid_audience(claims.aud) then
    return nil, ngx.HTTP_UNAUTHORIZED
  end
  return claims
end

return { verify = verify }
