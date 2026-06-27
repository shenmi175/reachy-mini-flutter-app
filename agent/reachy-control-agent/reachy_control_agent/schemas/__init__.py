"""Request, response, envelope, and WebSocket frame schemas.

Domain modules own v2 payload shapes. Routers should import response models from
these modules instead of returning undocumented dictionaries.
"""
