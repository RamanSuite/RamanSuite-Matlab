# RamanSuite examples

The two hands-on tutorials of the RamanSuite paper (Sec. 4). Run them from the
RamanSuite folder after `ramanSuiteOnPath`.

| Folder | Tutorial | Needs |
|---|---|---|
| `quickstart.m` | The README example: load, correct and fit one spectrum | nothing; the data are generated |
| `validation/` | Planted parameters recovered from single spectra, error calibration (`validate_recovery`); see `docs/validation.md` | nothing; the data are generated |
| `synthetic/` | 4.1 A synthetic temperature series generated from the forward model, put through the correction chain and the fits, and compared with what was planted | nothing; the data are generated |
| `TbFeO3/` | 4.2 A measured TbFeO3 series, raw counts to ω(T), Γ(T) and the spectral weight beside the susceptibility | `TbFeO3/data/`, from Zenodo: https://doi.org/10.5281/zenodo.25659827 |

## Tutorial 4.1: synthetic series

```matlab
ramanSuiteOnPath
addpath examples/synthetic
o = run_synthetic();                         % one realization, prints the comparison
o = run_synthetic(Noise=false);              % the correction-chain test
o = run_synthetic(Order="descending");       % the seeding-path check
o = run_synthetic(Background="le");          % continuum held <= data (see the paper)
s = validate_pulls(M=100);                   % error calibration over 100 realizations
```

Output goes to `synthetic/output/`: `constants_<order>.csv` (planted and
recovered ω0, C3, Γ0, Γ3 with errors and pulls), `chain_deviation.csv`
(deviation of the recovered χ'' from the planted one at each temperature) and
`pulls_summary.csv`.

## Tutorial 4.2: TbFeO3

```matlab
addpath examples/TbFeO3
o = run_tbfeo3(DataDir="examples/TbFeO3/data", wG=<resolution in cm^-1>);
```

`data/` holds `raw/` (one file per temperature, the temperature in the file
name), `dark.txt`, `si.txt`, `white.txt`, `white_dark.txt` and `chi.txt`.
The script writes a complete RamanSuite project to `TbFeO3/project/`, in which
every step keeps its output beside its `settings.json`.

TODO before release: deposit `TbFeO3/data/` with a DOI and add the link here.
