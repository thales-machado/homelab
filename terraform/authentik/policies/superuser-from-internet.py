user = request.context.get("pending_user")
via_tunnel = bool(request.http_request.headers.get("Cf-Connecting-Ip"))
return bool(user and user.is_superuser and via_tunnel)
