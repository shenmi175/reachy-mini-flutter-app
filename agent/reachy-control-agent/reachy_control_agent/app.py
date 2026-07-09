from __future__ import annotations

import logging
import sys

import uvicorn
from fastapi import FastAPI

from . import __version__
from . import config
from .app_route_runtime import create_route_runtime
from .app_wiring import build_route_handlers, build_route_services, create_app_from_runtime
from .routers.modules import router as modules_router


class _CameraFrameAccessLogFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        return "/api/v2/media/camera/frame" not in record.getMessage()


def _install_access_log_filters() -> None:
    logger = logging.getLogger("uvicorn.access")
    if not any(isinstance(item, _CameraFrameAccessLogFilter) for item in logger.filters):
        logger.addFilter(_CameraFrameAccessLogFilter())


def route_handlers():
    return build_route_handlers(APP_ROUTE_RUNTIME)


def route_services():
    return build_route_services(APP_ROUTE_RUNTIME)


def create_app() -> FastAPI:
    return create_app_from_runtime(
        runtime=APP_ROUTE_RUNTIME,
        title="Reachy Control Agent",
        version=__version__,
        modules_router=modules_router,
    )


APP_ROUTE_RUNTIME = create_route_runtime(version=__version__, patch_module=sys.modules[__name__])
_install_access_log_filters()
app = create_app()


def main() -> None:
    _install_access_log_filters()
    uvicorn.run("reachy_control_agent.app:app", host=config.HOST, port=config.PORT, reload=False)


if __name__ == "__main__":
    main()
