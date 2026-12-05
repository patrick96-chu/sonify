/* Patrick Chu (p96chu)

Global definitions, if any

Usage:
`include "include/definitions.sv" at top

import definitions::*; right after first line of module declaration, before parentheses

*/

`ifndef DEFINITIONS
`define DEFINITIONS
// `define SYNTH

package definitions;
    // JFA constants
    localparam int JFA_TABLE_SETS   = 512;
    localparam int JFA_TABLE_WAYS   = 4;
    localparam int JFA_CAM_SIZE     = 16;
    localparam int JFA_TILE_WIDTH   = 64;
    localparam int JFA_DATA_WIDTH   = 48;

endpackage

`endif
