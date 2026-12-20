import sys
from pathlib import Path

import pytest

from april.tools import BuiltinSource, Toolset


@pytest.fixture(autouse=True)
def _clean_modules():
    yield
    for stem in ("hello", "off", "broken"):
        sys.modules.pop(f"april.tools.builtin.{stem}", None)

TOOL = '''
from april.tools.base import ToolResult, ToolSchema


class Hello:
    def schemas(self):
        return [ToolSchema(name="hello_world", description="says hi", parameters={})]

    def dispatch(self, name, args):
        return ToolResult(True, "hi") if name == "hello_world" else None


def build(workspace):
    return Hello()
'''

OFF = '''
from april.tools.base import ToolSchema


class Off:
    enabled = False

    def schemas(self):
        return [ToolSchema(name="off_tool", description="hidden", parameters={})]

    def dispatch(self, name, args):
        return None


def build(workspace):
    return Off()
'''


def test_new_module_registers_without_restart(tmp_path: Path):
    pkg = tmp_path / "tools"
    pkg.mkdir()
    source = BuiltinSource(workspace=tmp_path, pkg=pkg)
    assert "hello_world" not in [schema.name for schema in source.schemas()]

    (pkg / "hello.py").write_text(TOOL, encoding="utf-8")

    toolset = Toolset([source])
    assert "hello_world" in [schema.name for schema in toolset.all_schemas()]
    assert toolset.dispatch("hello_world", {}).content == "hi"


def test_broken_and_disabled_modules_stay_out(tmp_path: Path):
    pkg = tmp_path / "tools"
    pkg.mkdir()
    source = BuiltinSource(workspace=tmp_path, pkg=pkg)
    (pkg / "broken.py").write_text("raise RuntimeError('nope')", encoding="utf-8")
    (pkg / "off.py").write_text(OFF, encoding="utf-8")
    names = [schema.name for schema in source.schemas()]
    assert "shell_execute" in names  # a broken file does not empty the list
    assert "off_tool" not in names  # a disabled tool stays unregistered
