# Parameters in tracking.m

Values in brackets are the ones set in the script. Typical ranges are from Appendix B of the thesis.

| Parameter | Meaning | Unit | Typical |
|---|---|---|---|
| `mm_pro_pixel` | Pixel to millimetre conversion (0.678) | mm/px | depends on camera setup |
| `fps_phys` | Physical frame rate of the recording (1519.889) | 1/s | 1000 to 1500 |
| `schwelle_rot` | Red-channel threshold for flame segmentation (0.40) | intensity 0 to 1 | 0.40 to 0.75 |
| `min_flaeche_start` | Minimum area to detect the start frame (300) | px | 300 to 3000 |
| `min_flaeche_frame` | Minimum connected area for a valid mask (180) | px | 180 to 1000 |
| `morph_radius` | Radius of the morphological opening (1) | px | 1 to 4 |
| `min_col_height_px` | Minimum column height to count as flame edge (5) | px | 5 to 12 |
| `use_fixed_window`, `max_phys_window_s` | Only track a fixed time window after the start (0.35) | s | |
| `glattN_lin` | Half window for the local linear regression (7) | frames | 7 to 9 |
| `glattN_flaeche` | Median window for the area (15) | frames | 5 to 15 |
| `w_med_top_frames` | Median window for the flame tip (5) | frames | 5 |
| `use_consistency`, `N_consistency`, `K_consistency` | Flame must be found in K of the last N frames (3 of 5) | frames | |
| `consistency_delay_frames` | Consistency filter only starts after this many frames (100) | frames | |
| `use_min_bbox`, `min_bbox_w_px`, `min_bbox_h_px` | Minimum bounding box size (25 x 25) | px | |
| `use_bottom_gate`, `gate_from_bottom_mm` | Height of the masked zone at the bottom (300) | mm | 20 to 300 |
| `use_gate_after_time`, `gate_start_phys_s` | Time from which the gate is active (0.25) | s | 0.05 to 0.25 |
| `interp_max_gap_frames` | Largest gap that gets filled linearly (175) | frames | |
| `speichere_jeden` | Save control images every n frames (10) | frames | 10 to 20 |
| `schreibe_csv`, `schreibe_xlsx`, `speichere_mat` | Which outputs to write | yes/no | |

## Quality values written per run

| Value | Meaning | Good if |
|---|---|---|
| `valid_ratio_event` | Share of frames with a detected flame during the event | > 0.8 |
| `roughness_h` | Noise of the height curve relative to its spread | < 0.15 |
| `event_duration_s` | Duration of the main event (area above 15 % of max) | |
