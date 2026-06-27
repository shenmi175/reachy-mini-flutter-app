from __future__ import annotations

from typing import Any


class PatchModuleRouteRuntimeMixin:
    """Compatibility bridge for old app-module patch based tests."""

    def __getattribute__(self, name: str) -> Any:
        if name == "__version__" or not name.startswith("_"):
            patch_module = object.__getattribute__(self, "_patch_module")
            if patch_module is not None:
                module_vars = vars(patch_module)
                if name in module_vars:
                    return module_vars[name]
        return object.__getattribute__(self, name)

    def __setattr__(self, name: str, value: Any) -> None:
        if name == "__version__" or not name.startswith("_"):
            patch_module = object.__getattribute__(self, "_patch_module")
            if patch_module is not None and name in vars(patch_module):
                setattr(patch_module, name, value)
                return
        object.__setattr__(self, name, value)
