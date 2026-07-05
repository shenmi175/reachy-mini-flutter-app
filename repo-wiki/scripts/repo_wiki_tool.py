#!/usr/bin/env python3
"""
repo_wiki_tool.py

A small, dependency-free helper for the repo-wiki-maintainer skill.
It performs deterministic repository scanning and template initialization.
It does NOT call LLMs and does NOT modify product code.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import fnmatch
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from typing import Dict, Iterable, List, Tuple, Optional, Any

DEFAULT_EXCLUDES = [
    ".git/**",
    ".hg/**",
    ".svn/**",
    ".agents/**",
    ".claude/**",
    "standalone-skills/**",
    "repo-wiki/**",
    "node_modules/**",
    "bower_components/**",
    "vendor/**",
    "dist/**",
    "build/**",
    "out/**",
    "target/**",
    ".next/**",
    ".nuxt/**",
    ".svelte-kit/**",
    ".turbo/**",
    ".cache/**",
    ".pytest_cache/**",
    ".mypy_cache/**",
    ".ruff_cache/**",
    ".venv/**",
    "venv/**",
    "env/**",
    "__pycache__/**",
    "coverage/**",
    ".coverage/**",
    "*.min.js",
    "*.map",
    "*.lockb",
    "repo-wiki/meta/repo-scan.json",
]

BINARY_EXTS = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".pdf", ".zip", ".gz", ".tgz", ".bz2", ".7z",
    ".mp4", ".mov", ".avi", ".mp3", ".wav", ".flac", ".woff", ".woff2", ".ttf", ".otf", ".eot",
    ".jar", ".class", ".pyc", ".pyo", ".so", ".dylib", ".dll", ".exe", ".bin", ".sqlite", ".db",
}

LANG_BY_EXT = {
    ".py": "Python",
    ".js": "JavaScript",
    ".jsx": "JavaScript React",
    ".ts": "TypeScript",
    ".tsx": "TypeScript React",
    ".mjs": "JavaScript",
    ".cjs": "JavaScript",
    ".go": "Go",
    ".rs": "Rust",
    ".java": "Java",
    ".kt": "Kotlin",
    ".kts": "Kotlin",
    ".cs": "C#",
    ".cpp": "C++",
    ".cc": "C++",
    ".cxx": "C++",
    ".c": "C",
    ".h": "C/C++ Header",
    ".hpp": "C++ Header",
    ".php": "PHP",
    ".rb": "Ruby",
    ".swift": "Swift",
    ".scala": "Scala",
    ".dart": "Dart",
    ".ex": "Elixir",
    ".exs": "Elixir",
    ".erl": "Erlang",
    ".hrl": "Erlang",
    ".sh": "Shell",
    ".bash": "Shell",
    ".zsh": "Shell",
    ".fish": "Shell",
    ".sql": "SQL",
    ".graphql": "GraphQL",
    ".gql": "GraphQL",
    ".proto": "Protocol Buffers",
    ".tf": "Terraform",
    ".yaml": "YAML",
    ".yml": "YAML",
    ".json": "JSON",
    ".toml": "TOML",
    ".xml": "XML",
    ".md": "Markdown",
    ".mdx": "MDX",
    ".html": "HTML",
    ".css": "CSS",
    ".scss": "SCSS",
    ".sass": "Sass",
    ".less": "Less",
}

IMPORTANT_FILENAMES = {
    "package.json", "pnpm-lock.yaml", "package-lock.json", "yarn.lock", "bun.lockb",
    "pyproject.toml", "requirements.txt", "requirements-dev.txt", "Pipfile", "poetry.lock", "uv.lock",
    "go.mod", "go.sum", "Cargo.toml", "Cargo.lock", "pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle",
    "Makefile", "Justfile", "Taskfile.yml", "Taskfile.yaml",
    "Dockerfile", "docker-compose.yml", "docker-compose.yaml", "compose.yml", "compose.yaml",
    "README.md", "AGENTS.md", "CLAUDE.md", ".env.example", ".env.sample",
    "tsconfig.json", "vite.config.ts", "vite.config.js", "next.config.js", "next.config.mjs", "next.config.ts",
    "pytest.ini", "tox.ini", "ruff.toml", ".eslintrc", ".eslintrc.json", "eslint.config.js", "eslint.config.mjs",
}

SYMBOL_PATTERNS: Dict[str, List[Tuple[str, str]]] = {
    ".py": [
        (r"^\s*class\s+([A-Za-z_][A-Za-z0-9_]*)", "class"),
        (r"^\s*(?:async\s+)?def\s+([A-Za-z_][A-Za-z0-9_]*)", "function"),
    ],
    ".js": [
        (r"^\s*(?:export\s+)?class\s+([A-Za-z_$][\w$]*)", "class"),
        (r"^\s*(?:export\s+)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)", "function"),
        (r"^\s*(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?\(", "function"),
    ],
    ".jsx": [],
    ".ts": [],
    ".tsx": [],
    ".go": [
        (r"^\s*func\s+(?:\([^)]*\)\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*\(", "function"),
        (r"^\s*type\s+([A-Za-z_][A-Za-z0-9_]*)\s+struct", "struct"),
        (r"^\s*type\s+([A-Za-z_][A-Za-z0-9_]*)\s+interface", "interface"),
    ],
    ".rs": [
        (r"^\s*(?:pub\s+)?(?:async\s+)?fn\s+([A-Za-z_][A-Za-z0-9_]*)", "function"),
        (r"^\s*(?:pub\s+)?struct\s+([A-Za-z_][A-Za-z0-9_]*)", "struct"),
        (r"^\s*(?:pub\s+)?enum\s+([A-Za-z_][A-Za-z0-9_]*)", "enum"),
        (r"^\s*(?:pub\s+)?trait\s+([A-Za-z_][A-Za-z0-9_]*)", "trait"),
    ],
    ".java": [
        (r"^\s*(?:public|private|protected)?\s*(?:final\s+)?(?:abstract\s+)?class\s+([A-Za-z_][A-Za-z0-9_]*)", "class"),
        (r"^\s*(?:public|private|protected)?\s*interface\s+([A-Za-z_][A-Za-z0-9_]*)", "interface"),
    ],
    ".cs": [
        (r"^\s*(?:public|private|protected|internal)?\s*(?:sealed\s+)?class\s+([A-Za-z_][A-Za-z0-9_]*)", "class"),
        (r"^\s*(?:public|private|protected|internal)?\s*interface\s+([A-Za-z_][A-Za-z0-9_]*)", "interface"),
    ],
}
SYMBOL_PATTERNS[".jsx"] = SYMBOL_PATTERNS[".js"]
SYMBOL_PATTERNS[".ts"] = SYMBOL_PATTERNS[".js"] + [
    (r"^\s*(?:export\s+)?interface\s+([A-Za-z_$][\w$]*)", "interface"),
    (r"^\s*(?:export\s+)?type\s+([A-Za-z_$][\w$]*)", "type"),
]
SYMBOL_PATTERNS[".tsx"] = SYMBOL_PATTERNS[".ts"]

IMPORT_PATTERNS: Dict[str, List[str]] = {
    ".py": [r"^\s*import\s+([A-Za-z0-9_\.]+)", r"^\s*from\s+([A-Za-z0-9_\.]+)\s+import"],
    ".js": [r"from\s+['\"]([^'\"]+)['\"]", r"require\(['\"]([^'\"]+)['\"]\)"],
    ".jsx": [],
    ".ts": [],
    ".tsx": [],
    ".go": [r"^\s*\"([^\"]+)\""],
    ".rs": [r"^\s*use\s+([^;]+);"],
    ".java": [r"^\s*import\s+([^;]+);"],
    ".cs": [r"^\s*using\s+([^;]+);"],
}
IMPORT_PATTERNS[".jsx"] = IMPORT_PATTERNS[".js"]
IMPORT_PATTERNS[".ts"] = IMPORT_PATTERNS[".js"]
IMPORT_PATTERNS[".tsx"] = IMPORT_PATTERNS[".js"]

ROUTE_PATTERNS = [
    # Express / Fastify-ish: app.get('/x'), router.post('/x')
    (re.compile(r"\b(?:app|router|server)\.(get|post|put|delete|patch|options|head)\s*\(\s*['\"]([^'\"]+)['\"]"), "http"),
    # FastAPI / Flask: @app.get('/x'), @router.post('/x')
    (re.compile(r"@(?:app|router|blueprint)\.(get|post|put|delete|patch|route)\s*\(\s*['\"]([^'\"]+)['\"]"), "http"),
    # Spring: @GetMapping("/x")
    (re.compile(r"@(GetMapping|PostMapping|PutMapping|DeleteMapping|PatchMapping|RequestMapping)\s*\(\s*(?:value\s*=\s*)?[\"']([^\"']+)[\"']"), "http"),
]

TEMPLATE_FILES: Dict[str, str] = {
    "repo-wiki/README.md": """# Repo Wiki\n\n本目录是面向 AI coding agents 的仓库知识库。它不是自动生成系统；只有维护者显式调用独立 skill 时才更新。\n\n## 使用方式\n\n- 想理解项目：先读 `index.md`。\n- 想找代码位置：读 `02-code-map.md` 和 `modules/`。\n- 想理解入口/API：读 `05-api-and-entrypoints.md` 和 `api/`。\n- 想理解业务链路：读 `06-business-flows.md` 和 `flows/`。\n\n## 维护规则\n\n- 重要结论尽量带 `path:line` 证据。\n- 不确定内容标记 `[待确认]`。\n- 保留 `human:keep` 保护块。\n""",
    "repo-wiki/index.md": """# Repo Wiki Index\n\n- 最后更新：待生成\n- 维护方式：手动调用独立 `repo-wiki-standalone-skill` 更新\n- 适用读者：AI coding agents 和维护者\n\n## 先读什么\n\n| 问题 | 先读页面 | 说明 |\n|---|---|---|\n| 项目是什么 | `00-overview.md` | 技术栈、入口、核心路径 |\n| 功能在哪里改 | `02-code-map.md` | 目录和模块索引 |\n| 系统如何串起来 | `01-architecture.md` | 模块边界和依赖方向 |\n| API/入口在哪里 | `05-api-and-entrypoints.md` | HTTP/CLI/worker/job/event |\n| 怎么验证 | `07-tests-and-quality.md` | 测试和质量命令 |\n\n## 模块索引\n\n| 模块 | 页面 | 主要路径 | 说明 |\n|---|---|---|---|\n| [待确认] |  |  |  |\n\n## 最近更新\n\n查看 `09-change-log.md`。\n""",
    "repo-wiki/00-overview.md": """# Project Overview\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 项目一句话说明\n\n[待确认]\n\n## 技术栈\n\n| 层 | 技术 | 证据 |\n|---|---|---|\n\n## 重要入口\n\n| 入口 | 文件 | 说明 |\n|---|---|---|\n\n## 最重要目录\n\n| 路径 | 作用 | 何时阅读 |\n|---|---|---|\n\n## 新代理上手路径\n\n1. 先读 `index.md`。\n2. 再读 `02-code-map.md`。\n3. 修改前查相关模块页和测试。\n\n## 待确认\n\n- 项目目的、运行方式和核心模块需要根据源码补充。\n""",
    "repo-wiki/01-architecture.md": """# Architecture\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 架构摘要\n\n[待确认]\n\n## 模块边界\n\n| 模块 | 职责 | 主要路径 | 对外入口 | 依赖 |\n|---|---|---|---|---|\n\n## 依赖方向\n\n```text\n[待确认]\n```\n\n## 关键运行链路\n\n| 场景 | 入口 | 关键调用 | 证据 |\n|---|---|---|---|\n\n## 约束和坑点\n\n- [待确认]\n""",
    "repo-wiki/02-code-map.md": """# Code Map\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：`repo-wiki/meta/repo-scan.md`\n\n## 目录地图\n\n| 路径 | 类型 | 作用 | 何时改 |\n|---|---|---|---|\n\n## 文件定位指南\n\n| 想做的事 | 优先搜索 | 先读文件 |\n|---|---|---|\n\n## 符号索引摘要\n\n| 符号 | 类型 | 文件 | 说明 |\n|---|---|---|---|\n\n## 路径变更记录\n\n- [待确认]\n""",
    "repo-wiki/03-runtime-and-commands.md": """# Runtime and Commands\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 安装命令\n\n| 场景 | 命令 | 证据 |\n|---|---|---|\n\n## 启动命令\n\n| 场景 | 命令 | 证据 |\n|---|---|---|\n\n## 测试 / Lint / 构建\n\n| 场景 | 命令 | 证据 |\n|---|---|---|\n\n## 运行环境\n\n| 项 | 说明 | 证据 |\n|---|---|---|\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/04-data-and-config.md": """# Data and Config\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 配置文件\n\n| 文件 | 作用 | 关键项 |\n|---|---|---|\n\n## 环境变量\n\n| 变量 | 作用 | 默认值/来源 | 证据 |\n|---|---|---|---|\n\n## 数据模型 / Schema\n\n| 名称 | 文件 | 说明 |\n|---|---|---|\n\n## 外部服务\n\n| 服务 | 使用位置 | 说明 |\n|---|---|---|\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/05-api-and-entrypoints.md": """# API and Entrypoints\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## HTTP/RPC 入口\n\n| 方法 | 路径 | 处理函数/文件 | 说明 |\n|---|---|---|---|\n\n## CLI 入口\n\n| 命令 | 文件 | 说明 |\n|---|---|---|\n\n## Worker / Job / Event 入口\n\n| 类型 | 文件 | 说明 |\n|---|---|---|\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/06-business-flows.md": """# Business Flows\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 核心流程索引\n\n| 流程 | 入口 | 关键模块 | 页面 |\n|---|---|---|---|\n\n## 流程详情\n\n### [待确认]\n\n1. 入口：[待确认]\n2. 校验：[待确认]\n3. 状态变更：[待确认]\n4. 输出/副作用：[待确认]\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/07-tests-and-quality.md": """# Tests and Quality\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 测试结构\n\n| 路径 | 类型 | 覆盖内容 |\n|---|---|---|\n\n## 必跑命令\n\n| 变更类型 | 命令 | 证据 |\n|---|---|---|\n\n## 关键测试\n\n| 测试文件 | 覆盖模块/流程 |\n|---|---|\n\n## 质量工具\n\n| 工具 | 配置 | 命令 |\n|---|---|---|\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/08-decisions.md": """# Decisions, Constraints, and Gotchas\n\n- 最后更新：待生成\n- 可信度：low\n- 主要证据：[待确认]\n\n## 架构决策\n\n| 决策 | 原因 | 证据 |\n|---|---|---|\n\n## 约束\n\n| 约束 | 影响 | 证据 |\n|---|---|---|\n\n## 常见坑点\n\n| 坑点 | 规避方式 | 证据 |\n|---|---|---|\n\n## 人工知识\n\n<!-- human:keep start -->\n<!-- 在这里写团队人工经验；skill 更新时必须保留。 -->\n<!-- human:keep end -->\n\n## 待确认\n\n- [待确认]\n""",
    "repo-wiki/09-change-log.md": """# Repo Wiki Change Log\n\n## 未生成\n\n- 触发原因：等待首次手动调用独立 `repo-wiki-standalone-skill`。\n- 待确认：全仓库扫描与第一版 wiki。\n""",
    "repo-wiki/meta/wiki_plan.yaml": """version: 1\nrepo_wiki:\n  language: zh-CN\n  update_mode: manual\n  audience: AI coding agents and maintainers\n  notes:\n    - text: 文档优先帮助 AI 代理定位代码；少写叙事，多写路径、入口、依赖、测试和修改点。\n      author: repo-wiki-standalone-skill\n  documents:\n    - path: repo-wiki/00-overview.md\n      title: Project Overview\n      goal: 说明项目目的、技术栈、启动入口和新代理上手路径。\n    - path: repo-wiki/01-architecture.md\n      title: Architecture\n      goal: 描述模块边界、依赖方向和关键运行链路。\n    - path: repo-wiki/02-code-map.md\n      title: Code Map\n      goal: 提供目录地图、符号摘要和代码定位指南。\n    - path: repo-wiki/03-runtime-and-commands.md\n      title: Runtime and Commands\n      goal: 记录安装、启动、测试、构建、lint 和运行环境。\n    - path: repo-wiki/04-data-and-config.md\n      title: Data and Config\n      goal: 记录配置、环境变量、数据模型和外部服务。\n    - path: repo-wiki/05-api-and-entrypoints.md\n      title: API and Entrypoints\n      goal: 记录 HTTP/RPC/CLI/worker/job/event 入口。\n    - path: repo-wiki/06-business-flows.md\n      title: Business Flows\n      goal: 记录跨模块核心业务流程。\n    - path: repo-wiki/07-tests-and-quality.md\n      title: Tests and Quality\n      goal: 记录测试结构、质量命令和验证策略。\n    - path: repo-wiki/08-decisions.md\n      title: Decisions and Gotchas\n      goal: 记录架构决策、约束、坑点和人工知识。\n    - path: repo-wiki/09-change-log.md\n      title: Repo Wiki Change Log\n      goal: 记录每次手动更新。\nscope:\n  include:\n    - "**/*"\n  exclude:\n    - ".git/**"\n    - ".agents/**"\n    - ".claude/**"\n    - "standalone-skills/**"\n    - "repo-wiki/**"\n    - "node_modules/**"\n    - "dist/**"\n    - "build/**"\n    - ".next/**"\n    - ".venv/**"\n    - "venv/**"\n    - "coverage/**"\n    - "repo-wiki/meta/repo-scan.json"\nprotected_blocks:\n  start: "<!-- human:keep start -->"\n  end: "<!-- human:keep end -->"\n""",
    "repo-wiki/modules/.gitkeep": "",
    "repo-wiki/flows/.gitkeep": "",
    "repo-wiki/api/.gitkeep": "",
    "repo-wiki/meta/.gitkeep": "",
}


def run(cmd: List[str], cwd: Path) -> Tuple[int, str, str]:
    try:
        p = subprocess.run(cmd, cwd=str(cwd), text=True, capture_output=True, check=False)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except FileNotFoundError as e:
        return 127, "", str(e)


def rel(path: Path, root: Path) -> str:
    return path.relative_to(root).as_posix()


def matches_any(path: str, patterns: Iterable[str]) -> bool:
    return any(fnmatch.fnmatch(path, pat) or fnmatch.fnmatch("/" + path, pat) for pat in patterns)


def is_probably_binary(path: Path) -> bool:
    if path.suffix.lower() in BINARY_EXTS:
        return True
    try:
        with path.open("rb") as f:
            chunk = f.read(2048)
        return b"\0" in chunk
    except OSError:
        return True


def read_text(path: Path, limit: int = 500_000) -> str:
    try:
        data = path.read_bytes()[:limit]
        return data.decode("utf-8", errors="replace")
    except OSError:
        return ""


def line_count(text: str) -> int:
    if not text:
        return 0
    return text.count("\n") + (0 if text.endswith("\n") else 1)


def extract_symbols(path: Path, text: str, max_symbols: int = 80) -> List[Dict[str, Any]]:
    suffix = path.suffix.lower()
    patterns = SYMBOL_PATTERNS.get(suffix, [])
    out: List[Dict[str, Any]] = []
    if not patterns:
        return out
    compiled = [(re.compile(p), kind) for p, kind in patterns]
    for i, line in enumerate(text.splitlines(), start=1):
        for rx, kind in compiled:
            m = rx.search(line)
            if m:
                out.append({"name": m.group(1), "kind": kind, "line": i})
                break
        if len(out) >= max_symbols:
            break
    return out


def extract_imports(path: Path, text: str, max_imports: int = 80) -> List[Dict[str, Any]]:
    suffix = path.suffix.lower()
    patterns = IMPORT_PATTERNS.get(suffix, [])
    out: List[Dict[str, Any]] = []
    if not patterns:
        return out
    compiled = [re.compile(p) for p in patterns]
    for i, line in enumerate(text.splitlines(), start=1):
        for rx in compiled:
            m = rx.search(line)
            if m:
                out.append({"target": m.group(1).strip(), "line": i})
                break
        if len(out) >= max_imports:
            break
    return out


def extract_routes(path: Path, text: str, max_routes: int = 80) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    lines = text.splitlines()
    for i, line in enumerate(lines, start=1):
        for rx, typ in ROUTE_PATTERNS:
            m = rx.search(line)
            if m:
                method = m.group(1)
                route = m.group(2)
                out.append({"type": typ, "method": method.upper(), "route": route, "line": i})
                break
        if len(out) >= max_routes:
            break
    return out


def parse_package_json(path: Path) -> Dict[str, Any]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}
    scripts = data.get("scripts") if isinstance(data.get("scripts"), dict) else {}
    deps = {}
    for key in ["dependencies", "devDependencies", "peerDependencies", "optionalDependencies"]:
        val = data.get(key)
        if isinstance(val, dict):
            deps[key] = sorted(val.keys())[:80]
    return {"scripts": scripts, "dependencies": deps, "packageManager": data.get("packageManager")}


def parse_pyproject(path: Path) -> Dict[str, Any]:
    text = read_text(path, 200_000)
    out: Dict[str, Any] = {}
    # Lightweight hints only; avoid depending on tomllib version behavior.
    project_name = re.search(r"(?m)^name\s*=\s*[\"']([^\"']+)[\"']", text)
    if project_name:
        out["name"] = project_name.group(1)
    tools = sorted(set(re.findall(r"(?m)^\[tool\.([^\]\s]+)", text)))
    if tools:
        out["tools"] = tools
    scripts = sorted(set(re.findall(r"(?m)^([A-Za-z0-9_\-]+)\s*=\s*[\"'][^\"']+[\"']", text)))[:50]
    if scripts:
        out["possible_keys"] = scripts
    return out


def collect_files(root: Path, excludes: List[str], includes: List[str], max_files: int, max_file_size: int) -> List[Path]:
    files: List[Path] = []
    for dirpath, dirnames, filenames in os.walk(root):
        d = Path(dirpath)
        rel_dir = "." if d == root else rel(d, root)
        # Mutate dirnames to prune excluded dirs early.
        keep_dirs = []
        for name in dirnames:
            candidate = name if rel_dir == "." else f"{rel_dir}/{name}"
            candidate_slash = candidate.rstrip("/") + "/**"
            if matches_any(candidate, excludes) or matches_any(candidate_slash, excludes):
                continue
            keep_dirs.append(name)
        dirnames[:] = keep_dirs
        for name in filenames:
            p = d / name
            rp = rel(p, root)
            if includes and not matches_any(rp, includes):
                continue
            if matches_any(rp, excludes):
                continue
            try:
                st = p.stat()
            except OSError:
                continue
            if st.st_size > max_file_size:
                # keep important configs even if larger? no, avoid huge context.
                continue
            if is_probably_binary(p):
                continue
            files.append(p)
            if len(files) >= max_files:
                return files
    return sorted(files, key=lambda x: rel(x, root))


def git_info(root: Path) -> Dict[str, Any]:
    info: Dict[str, Any] = {"is_git_repo": False}
    code, out, _ = run(["git", "rev-parse", "--show-toplevel"], root)
    if code == 0:
        info["is_git_repo"] = True
        info["git_root"] = out
        _, branch, _ = run(["git", "branch", "--show-current"], root)
        _, commit, _ = run(["git", "rev-parse", "--short", "HEAD"], root)
        _, status, _ = run(["git", "status", "--short"], root)
        info.update({"branch": branch, "commit": commit, "status_short": status.splitlines()[:200]})
    return info


def init_repo(root: Path, force: bool = False) -> None:
    created = []
    skipped = []
    for path, content in TEMPLATE_FILES.items():
        p = root / path
        p.parent.mkdir(parents=True, exist_ok=True)
        if p.exists() and not force:
            skipped.append(path)
            continue
        p.write_text(content, encoding="utf-8")
        created.append(path)
    print(json.dumps({"created": created, "skipped_existing": skipped}, ensure_ascii=False, indent=2))


def scan_repo(root: Path, args: argparse.Namespace) -> Dict[str, Any]:
    includes = args.include or []
    excludes = DEFAULT_EXCLUDES + (args.exclude or [])
    files = collect_files(root, excludes, includes, args.max_files, args.max_file_size)
    now = _dt.datetime.now().astimezone().isoformat(timespec="seconds")
    result: Dict[str, Any] = {
        "generated_at": now,
        "root": str(root),
        "git": git_info(root),
        "limits": {"max_files": args.max_files, "max_file_size": args.max_file_size},
        "scope": {"include": includes or ["**/*"], "exclude": excludes},
        "summary": {},
        "important_files": [],
        "files": [],
        "symbols": [],
        "imports": [],
        "routes": [],
        "package_hints": {},
    }
    lang_counts: Dict[str, int] = {}
    ext_counts: Dict[str, int] = {}
    total_size = 0
    top_dirs: Dict[str, int] = {}
    important = []

    for p in files:
        rp = rel(p, root)
        st = p.stat()
        total_size += st.st_size
        ext = p.suffix.lower() or "[no extension]"
        lang = LANG_BY_EXT.get(p.suffix.lower(), "Other")
        lang_counts[lang] = lang_counts.get(lang, 0) + 1
        ext_counts[ext] = ext_counts.get(ext, 0) + 1
        top = rp.split("/", 1)[0]
        top_dirs[top] = top_dirs.get(top, 0) + 1
        if p.name in IMPORTANT_FILENAMES or rp.startswith(".github/workflows/"):
            important.append(rp)
        text = read_text(p, args.max_file_size)
        lc = line_count(text)
        file_item = {"path": rp, "size": st.st_size, "lines": lc, "language": lang}
        result["files"].append(file_item)
        for sym in extract_symbols(p, text, args.max_symbols_per_file):
            result["symbols"].append({"file": rp, **sym})
        for imp in extract_imports(p, text, args.max_imports_per_file):
            result["imports"].append({"file": rp, **imp})
        for route in extract_routes(p, text, args.max_routes_per_file):
            result["routes"].append({"file": rp, **route})

    result["important_files"] = sorted(important)
    result["summary"] = {
        "file_count": len(files),
        "total_size_bytes": total_size,
        "languages": sorted(lang_counts.items(), key=lambda x: (-x[1], x[0])),
        "extensions": sorted(ext_counts.items(), key=lambda x: (-x[1], x[0]))[:40],
        "top_dirs": sorted(top_dirs.items(), key=lambda x: (-x[1], x[0]))[:40],
        "symbol_count": len(result["symbols"]),
        "import_count": len(result["imports"]),
        "route_count": len(result["routes"]),
    }

    # package hints
    pkg = root / "package.json"
    if pkg.exists():
        result["package_hints"]["package.json"] = parse_package_json(pkg)
    pyproject = root / "pyproject.toml"
    if pyproject.exists():
        result["package_hints"]["pyproject.toml"] = parse_pyproject(pyproject)

    return result


def write_scan_outputs(root: Path, result: Dict[str, Any], json_path: Optional[str], md_path: Optional[str]) -> None:
    json_target = root / (json_path or "repo-wiki/meta/repo-scan.json")
    md_target = root / (md_path or "repo-wiki/meta/repo-scan.md")
    json_target.parent.mkdir(parents=True, exist_ok=True)
    md_target.parent.mkdir(parents=True, exist_ok=True)
    json_target.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    md_target.write_text(render_scan_markdown(result), encoding="utf-8")
    print(f"wrote {json_target.relative_to(root)}")
    print(f"wrote {md_target.relative_to(root)}")


def render_scan_markdown(result: Dict[str, Any]) -> str:
    s = result["summary"]
    git = result.get("git", {})
    lines: List[str] = []
    lines.append("# Repo Scan")
    lines.append("")
    lines.append(f"- Generated at: {result['generated_at']}")
    lines.append(f"- Files scanned: {s['file_count']}")
    lines.append(f"- Total size: {s['total_size_bytes']} bytes")
    if git.get("is_git_repo"):
        lines.append(f"- Git branch: {git.get('branch') or '[unknown]'}")
        lines.append(f"- Git commit: {git.get('commit') or '[unknown]'}")
    lines.append("")

    lines.append("## Languages")
    lines.append("")
    lines.append("| Language | Files |")
    lines.append("|---|---:|")
    for lang, count in s["languages"][:30]:
        lines.append(f"| {lang} | {count} |")
    lines.append("")

    lines.append("## Top directories")
    lines.append("")
    lines.append("| Directory | Files |")
    lines.append("|---|---:|")
    for d, count in s["top_dirs"][:40]:
        lines.append(f"| `{d}` | {count} |")
    lines.append("")

    if result.get("important_files"):
        lines.append("## Important files")
        lines.append("")
        for p in result["important_files"][:120]:
            lines.append(f"- `{p}`")
        lines.append("")

    pkg = result.get("package_hints", {})
    if pkg:
        lines.append("## Package / command hints")
        lines.append("")
        for name, data in pkg.items():
            lines.append(f"### `{name}`")
            if isinstance(data, dict) and data.get("scripts"):
                lines.append("")
                lines.append("Scripts:")
                for k, v in list(data["scripts"].items())[:80]:
                    lines.append(f"- `{k}`: `{v}`")
            if isinstance(data, dict) and data.get("packageManager"):
                lines.append(f"- packageManager: `{data['packageManager']}`")
            if isinstance(data, dict) and data.get("tools"):
                lines.append(f"- tools: {', '.join(data['tools'])}")
            lines.append("")

    if result.get("routes"):
        lines.append("## Route candidates")
        lines.append("")
        lines.append("| Method | Route | File |")
        lines.append("|---|---|---|")
        for r in result["routes"][:120]:
            lines.append(f"| `{r['method']}` | `{r['route']}` | `{r['file']}:{r['line']}` |")
        lines.append("")

    if result.get("symbols"):
        lines.append("## Symbol candidates")
        lines.append("")
        lines.append("| Symbol | Kind | File |")
        lines.append("|---|---|---|")
        for sym in result["symbols"][:200]:
            lines.append(f"| `{sym['name']}` | {sym['kind']} | `{sym['file']}:{sym['line']}` |")
        lines.append("")

    lines.append("## File inventory sample")
    lines.append("")
    lines.append("| File | Language | Lines | Size |")
    lines.append("|---|---|---:|---:|")
    for f in result.get("files", [])[:300]:
        lines.append(f"| `{f['path']}` | {f['language']} | {f['lines']} | {f['size']} |")
    lines.append("")
    lines.append("---")
    lines.append("This scan is a navigation aid. Verify conclusions by reading source files directly.")
    lines.append("")
    return "\n".join(lines)


def changed_files(root: Path, base: str, out_path: str) -> int:
    if not (root / ".git").exists() and run(["git", "rev-parse", "--is-inside-work-tree"], root)[0] != 0:
        text = "# Changed Files\n\nNot a Git repository; no diff available.\n"
        (root / out_path).parent.mkdir(parents=True, exist_ok=True)
        (root / out_path).write_text(text, encoding="utf-8")
        print(f"wrote {out_path}")
        return 0
    code, names, err = run(["git", "diff", "--name-status", base], root)
    if code != 0:
        text = f"# Changed Files\n\nCommand failed: `git diff --name-status {base}`\n\n```\n{err}\n```\n"
        (root / out_path).parent.mkdir(parents=True, exist_ok=True)
        (root / out_path).write_text(text, encoding="utf-8")
        print(f"wrote {out_path}")
        return code
    _, stat, _ = run(["git", "diff", "--stat", base], root)
    _, status, _ = run(["git", "status", "--short"], root)
    lines = [
        "# Changed Files",
        "",
        f"- Generated at: {_dt.datetime.now().astimezone().isoformat(timespec='seconds')}",
        f"- Base: `{base}`",
        "",
        "## `git diff --name-status`",
        "",
        "```text",
        names or "[no diff]",
        "```",
        "",
        "## `git diff --stat`",
        "",
        "```text",
        stat or "[no diff]",
        "```",
        "",
        "## Working tree status",
        "",
        "```text",
        status or "[clean]",
        "```",
        "",
    ]
    target = root / out_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {out_path}")
    return 0


def check_wiki(root: Path) -> int:
    wiki = root / "repo-wiki"
    errors: List[str] = []
    warnings: List[str] = []
    required = [
        "index.md", "00-overview.md", "01-architecture.md", "02-code-map.md",
        "03-runtime-and-commands.md", "04-data-and-config.md", "05-api-and-entrypoints.md",
        "06-business-flows.md", "07-tests-and-quality.md", "08-decisions.md", "09-change-log.md",
        "meta/wiki_plan.yaml", "meta/repo-scan.md",
    ]
    if not wiki.exists():
        errors.append("repo-wiki/ does not exist")
    else:
        for r in required:
            if not (wiki / r).exists():
                warnings.append(f"missing repo-wiki/{r}")
        # local markdown link check for simple relative .md links
        for md in wiki.rglob("*.md"):
            text = read_text(md, 300_000)
            for m in re.finditer(r"\[[^\]]+\]\(([^)]+\.md)(?:#[^)]+)?\)", text):
                href = m.group(1)
                if href.startswith("http://") or href.startswith("https://"):
                    continue
                target = (md.parent / href).resolve()
                try:
                    target.relative_to(root.resolve())
                except ValueError:
                    warnings.append(f"link leaves repo: {md.relative_to(root)} -> {href}")
                    continue
                if not target.exists():
                    warnings.append(f"broken link: {md.relative_to(root)} -> {href}")
    report = {
        "ok": not errors,
        "errors": errors,
        "warnings": warnings,
        "checked_at": _dt.datetime.now().astimezone().isoformat(timespec="seconds"),
    }
    out = root / "repo-wiki/meta/wiki-check.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 1 if errors else 0


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Repo Wiki helper tool")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_init = sub.add_parser("init", help="Create repo-wiki template files without overwriting existing files")
    p_init.add_argument("--root", default=".")
    p_init.add_argument("--force", action="store_true", help="Overwrite existing template files")

    p_scan = sub.add_parser("scan", help="Scan repository and write repo-wiki/meta/repo-scan.{json,md}")
    p_scan.add_argument("--root", default=".")
    p_scan.add_argument("--output-json", default="repo-wiki/meta/repo-scan.json")
    p_scan.add_argument("--output-md", default="repo-wiki/meta/repo-scan.md")
    p_scan.add_argument("--include", action="append", help="Include glob; can be repeated")
    p_scan.add_argument("--exclude", action="append", help="Exclude glob; can be repeated")
    p_scan.add_argument("--max-files", type=int, default=10_000)
    p_scan.add_argument("--max-file-size", type=int, default=500_000)
    p_scan.add_argument("--max-symbols-per-file", type=int, default=80)
    p_scan.add_argument("--max-imports-per-file", type=int, default=80)
    p_scan.add_argument("--max-routes-per-file", type=int, default=80)

    p_changed = sub.add_parser("changed", help="Write git changed files summary")
    p_changed.add_argument("--root", default=".")
    p_changed.add_argument("--base", default="HEAD~1")
    p_changed.add_argument("--output-md", default="repo-wiki/meta/changed-files.md")

    p_check = sub.add_parser("check", help="Check repo-wiki basic structure")
    p_check.add_argument("--root", default=".")

    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    if not root.exists():
        print(f"root does not exist: {root}", file=sys.stderr)
        return 2
    if args.cmd == "init":
        init_repo(root, force=args.force)
        return 0
    if args.cmd == "scan":
        result = scan_repo(root, args)
        write_scan_outputs(root, result, args.output_json, args.output_md)
        return 0
    if args.cmd == "changed":
        return changed_files(root, args.base, args.output_md)
    if args.cmd == "check":
        return check_wiki(root)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
