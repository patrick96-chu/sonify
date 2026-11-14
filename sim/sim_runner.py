import os
import sys
from pathlib import Path
from cocotb_tools.runner import get_runner

def sim_runner(source_func, hdl_toplevel, test_module, parameters={}):
    sim = os.getenv("SIM", "verilator")

    proj_path = Path(__file__).resolve().parent.parent
    # sys.path.append(str(proj_path / "sim" / "model"))
    hdl_dir = proj_path / "hdl"

    # os.environ["PYTHONPATH"] = str(proj_path)

    sources = source_func(hdl_dir)

    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        always=True,
        build_args=["-Wall", "--trace", "--trace-structs"],
        parameters=parameters,
        timescale = ('1ns','1ps'),
        waves=True
    )

    test_dir = proj_path / "sim" / "tests"
    if str(test_dir) not in sys.path:
        sys.path.append(str(test_dir))

    runner.test(
        hdl_toplevel=hdl_toplevel,
        test_module=test_module,
        # extra_env={"PYTHONPATH": str(proj_path)},
        # build_dir=target_build_dir,
        waves=True,
    )

def sim_jfa_stencil():
    def source_func(hdl_dir):
        return [hdl_dir / "jfa_stencil.sv"]

    hdl_toplevel = "jfa_stencil"
    test_module = "sim_jfa_stencil"
    parameters = {"MAX_TILE_WIDTH": 64, "DATA_WIDTH": 48}

    sim_runner(source_func, hdl_toplevel, test_module, parameters)

if __name__ == "__main__":
    sim_jfa_stencil()
