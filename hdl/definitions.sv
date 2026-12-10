/* Patrick Chu (p96chu)

Global definitions, if any

Usage:
`include "definitions.sv" at top

import definitions::*; right after first line of module declaration, before parentheses

*/

`ifndef DEFINITIONS
`define DEFINITIONS
// `define SYNTH

/* verilator lint_off UNUSEDPARAM */
package definitions;
    // DRAM address offsets
    localparam [23:0] SDDATA_ADDR_OFFSET = 24'h000000; // < 2**15 words
    localparam [23:0] DESTID_ADDR_OFFSET = 24'h020000; // < 2**13 words
    localparam [23:0] PRGB_A_ADDR_OFFSET = 24'h040000; // < 2**18 words
    localparam [23:0] PRGB_B_ADDR_OFFSET = 24'h080000; // < 2**18 words
    localparam [23:0] SDID_A_ADDR_OFFSET = 24'h0C0000; // < 2**17 words
    localparam [23:0] SDID_B_ADDR_OFFSET = 24'h100000; // < 2**17 words
    localparam [23:0] TARGET_ADDR_OFFSET = 24'h180000; // < 2**14 words, sonify target image (5 rgb / word)

    // Animation constants
    localparam int ANIMATION_STEPS = 128; // 129 unique frames total

    // JFA constants
    localparam int JFA_TABLE_SETS   = 512;
    localparam int JFA_TABLE_WAYS   = 4;
    localparam int JFA_CAM_SIZE     = 16;
    localparam int JFA_TILE_WIDTH   = 64;
    localparam int JFA_DATA_WIDTH   = 48;

endpackage
/* verilator lint_on UNUSEDPARAM */
`endif
