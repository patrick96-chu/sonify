import os
import sys
import argparse
from pathlib import Path
from cocotb_tools.runner import get_runner

def sim_runner(source_func, hdl_toplevel, test_module, parameters={}):
    sim = os.getenv("SIM", "verilator")

    proj_path = Path(__file__).resolve().parent.parent
    # sys.path.append(str(proj_path / "sim" / "model"))
    hdl_dir = proj_path / "hdl"

    # os.environ["PYTHONPATH"] = str(proj_path)

    sources = source_func(hdl_dir)
    includes = [ hdl_dir ]

    runner = get_runner(sim)
    runner.build(
        sources=sources,
        includes=includes,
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

def sim_jfa_comparison():
    def source_func(hdl_dir):
        return [hdl_dir / "jfa_comparison.sv"]

    hdl_toplevel = "jfa_comparison"
    test_module = "sim_jfa_comparison"
    parameters = {"DATA_WIDTH": 48}

    sim_runner(source_func, hdl_toplevel, test_module, parameters)

def sim_jfa_seed_table():
    def source_func(hdl_dir):
        return [hdl_dir / "jfa_seed_table.sv"]

    hdl_toplevel = "jfa_seed_table"
    test_module = "sim_jfa_seed_table"
    parameters = {"WAYS": 4, "SETS": 512, "CAM_SIZE": 16}

    sim_runner(source_func, hdl_toplevel, test_module, parameters)

def sim_jfa_top():
    def source_func(hdl_dir):
        sources = list(hdl_dir.glob("jfa*.sv"))
        sources += [ hdl_dir / f for f in ["xpm_fifo_sync_wrapper.sv", "pipeliner.sv", "definitions.sv"]]
        return sources

    hdl_toplevel = "jfa_top"
    test_module = "sim_jfa_top"
    parameters = {}

    sim_runner(source_func, hdl_toplevel, test_module, parameters)

def sim_animation_schedule():
    def source_func(hdl_dir):
        sources = [ hdl_dir / f for f in ["animation_schedule.sv", "definitions.sv"]]
        return sources

    hdl_toplevel = "animation_schedule"
    test_module = "sim_animation_schedule"
    parameters = {}

    sim_runner(source_func, hdl_toplevel, test_module, parameters)
if __name__ == "__main__":
    modules = {
        name[4:]: func
        for name, func in globals().items()
        if name.startswith("sim_")
        and name != "sim_runner"
        and callable(func)
    }

    parser = argparse.ArgumentParser()
    parser.add_argument("module_name", choices=modules.keys())
    args = parser.parse_args()

    modules[args.module_name]()
