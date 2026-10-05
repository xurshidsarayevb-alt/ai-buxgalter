from fastapi import Request
from redis.exceptions import RedisError

from app.core.errors import AppError
from app.core.security import private_bucket

SCRIPT = """
local count = redis.call('INCR', KEYS[1])
if count == 1 then redis.call('EXPIRE', KEYS[1], ARGV[1]) end
return count
"""


async def limit_auth(request: Request, identifier: str | None = None) -> None:
    settings = request.app.state.settings
    ip = request.client.host if request.client else "unknown"
    buckets = [("ip:" + ip, settings.auth_ip_limit)]
    if identifier:
        buckets.append(("identity:" + identifier, settings.auth_identifier_limit))
    try:
        for raw, limit in buckets:
            key = "auth-limit:" + private_bucket(settings, raw)
            count = await request.app.state.resources.redis.eval(SCRIPT, 1, key, 60)
            if count > limit:
                raise AppError("RATE_LIMITED", "Bir daqiqadan keyin qayta urinib ko‘ring", 429)
    except RedisError:
        raise AppError("AUTH_UNAVAILABLE", "Kirish xizmati vaqtincha mavjud emas", 503) from None
