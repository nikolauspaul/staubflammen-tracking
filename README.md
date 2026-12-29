# staubflammen-tracking

MATLAB scripts from my master's thesis *Vermessung von Staubflammen um Störkörper mittels Hochgeschwindigkeitskamera* (Montanuniversität Leoben, Chair of Thermal Processing Technology, 2025).

The thesis looks at how obstacles change the propagation of dust flames (corn starch in air). There were no sensors on the test rig, so everything comes from high-speed video. These scripts turn the videos into time series for flame height, width, area, front velocity and rate of area change, and then compare the obstacle setups against the empty chamber.

## What's in here

| File | What it does |
|---|---|
| `tracking.m` | Analyses one video. Finds the ignition frame, segments the flame in the red channel, keeps the largest connected blob and tracks its bounding box frame by frame. Writes `*_metrics.csv/.xlsx/.mat` plus control images. Every run is added to `results/_master_params_log.csv`. |
| `batch_tracking.m` | Runs `tracking.m` over every video in a folder with the same parameters. Writes a summary and an error log. |
| `analyse.m` | Statistics across all runs. Peak values per setup (mean and standard error), values normalised to the empty reference setup, a quadratic fit over the blockage ratio with a bootstrap confidence interval, and averaged time curves per setup. |
| `docs/parameter.md` | What the tracking parameters mean. |
| `docs/run_conditions_vorlage.csv` | Column layout for the run conditions file that `analyse.m` needs. |

## How to run it

1. Put the videos (`.mp4` or `.mov`) in one folder.
2. Set `mm_pro_pixel` and `fps_phys` at the top of `tracking.m` for your recording. Setting `FORCE_CALIBRATE = true` lets you measure the scale by clicking two points with a known distance.
3. Try one video with `tracking.m` and look at the overlay and histogram images in `results/<video>/` to check the threshold.
4. Run `batch_tracking.m` and choose the video folder.
5. Fill in `results/run_conditions.xlsx` (sheet `runs`) with one row per video, see the template in `docs/`.
6. Run `analyse.m`. Output goes to `results_ANALYSE/`.

Needs MATLAB with the Image Processing Toolbox. Variable names and comments are in German, as in the thesis.

## How the tracking works, roughly

- **Start:** the first frame where the red channel above `schwelle_rot` covers at least `min_flaeche_start` pixels.
- **Segmentation:** red-channel threshold, morphological opening, hole filling, removing small regions, then only the largest component.
- **Gate:** after `gate_start_phys_s`, or once the flame has lifted off, the lower part of the chamber is masked out so the ignition zone and re-ignitions don't count as the flame.
- **Consistency filter:** a frame only counts if the flame was found in at least `K_consistency` of the last `N_consistency` frames.
- **Velocities:** local linear regression over a sliding window (`loclin_smooth`), not a plain derivative, because the edge position is noisy at 1500 fps.
- **Quality:** `valid_ratio_event` (share of valid frames during the event) and `roughness_h` (how noisy the height curve is) are logged for every run.

## Notes

- The videos and measurement data are not part of this repo.
- These are the scripts printed in Appendix A of the thesis, cleaned up a bit. `SAVE_PLOTS` and `SAVE_TABLES` were missing in the printed `analyse.m` and are now defined at the top. An unused block was removed. The fit in the normalised analysis now also runs when plots are switched off. The results don't change.
