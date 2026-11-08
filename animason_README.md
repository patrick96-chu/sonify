# Interpolation
Flow:
0. Assume DRAM contains 16-bit permutation destination ID
1. Before each frame, in order of seed IDs, read permutation destination, calculate next location, store into seedID -> (X, Y, RGB)
2. Increment frame timestep register, repeat from step 1

# JFA

Flow:
1. Read tile of seed IDs from DRAM into BRAM prefetch FIFO A/B
  - Optional DRAM access optimization: FIFO last 14 columns
2. Read seedID -> (X, Y, RGB) into seed cache A/B (search in seed cache A/B, then DRAM read)
  - Optional DRAM access optimization: also search in seed cache B/A using true dual-port function, if possible
3. For each JFA pass:
  - Load each JFA cell into stencil once via seed buffer (FIFO A/B) and seed cache A/B access every cycle
  - calculate best candidate from stencil every valid cycle
  - write best seed ID into next seed buffer (FIFO B/A)
4. At end of 3 JFA passes, seed ID (FIFO B/A) to RGB via seed cache A/B access
5. Write RGB to frame buffer (DRAM) (5 rgb888 / word)
6. Write updated seedID to frame buffer (DRAM) (8 seeds / word)

- Steps 1-2 can happen as soon as destination buffers no longer in use

## Seed disappearance
If no pixels contain a seed, it is lost forever. The seed must be reintroduced at some point.
We leave this as a future optimization for further visual appeal.

# DRAM Memory Arbiter

## Write

One-time writes / from upstream:
- seedID -> (X, Y, RGB) (only RGB), from initial image input method
  - 2 entries / word
  - 28800 words
- seedID -> destination ID, from Sonify algorithm
  - 8 entries / word
  - 7200 words

Once per frame writes:
- seedID -> (X, Y, RGB) (only X, Y), from Interpolation
  - 2 entries / word
  - 28800 words / frame

Once per tile writes (390 tiles / frame):
- 720p pixel -> seedID, from JFA final pass
  - 8 entries / word
  - 400 words / tile (worst case), 350 words / tile (best typical case)
- 720p pixel -> RGB, from JFA final pass
  - 5 entries / word
  - 500 words / tile (typical case)


## Read

Once per frame reads:
- 720p pixel -> RGB, by HDMI
  - 5 entries / word
  - 184320 words / frame
  - actually access 256 or 512 words at a time, triggered by HDMI FIFO prog_empty
- seedID -> destination ID, by Interpolation
  - 8 entries / word
  - 7200 words

Once per tile reads:
- 720p pixel -> seedID, by JFA tile prefetch
  - 8 entries / word
  - 576 words / tile (typical case)
- seedID -> (X, Y, RGB), by JFA tile prefetch
  - 2 entries / word
  - 120 words / tile (average case), 180 words / tile (average worst case)
  - may end up having some random access misses if cache is not large enough, otherwise visual artifacts should be small enough
