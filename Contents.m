% RamanSuite
% Version 0.1.1 (R2024b) 31-Dec-2026
%
% A general-purpose Raman spectroscopy analysis application for MATLAB. A
% parameter dependent raman spctrum obtained from any instrument's file format can be fitted.
%
% Launching
%   RamanSuite        - open the window (what the Apps toolstrip runs)
%   raman.app.Habits  - what this user usually picks, learned by watching
%   RamanApp          - the application object itself
%   startup           - put the suite on the path, from the source tree
%
% The pipeline, stage by stage
%   raman.io.scanFolder      - 1  read a folder of spectra
%   raman.io.MetaRules       -    what the filenames say about each one
%   raman.correct            - 2  dark, calibration, response, baseline, Bose, normalise
%   raman.fit.fitSpectrum    - 3  fit a model to one spectrum
%   raman.fit.fitSet         -    and to a whole series
%   raman.peaks.track        - 4  follow every peak across the series
%   raman.physics            - 5  anharmonic, order parameter, spectral weight
%   raman.figures            - 6  publication figures, with their numbers
%
% The data model
%   raman.Spectrum           - one spectrum: x, y, units, metadata, provenance
%   raman.SpectrumSet        - a collection of them, sharing a metadata table
%   raman.model.Component    - one additive model term
%   raman.model.library      - every component, built in or your own
%   raman.project.Project    - the folder everything is written into
%   raman.project.layout     - the structure of that folder, as data
%
% Tests
%   test_fit_engine, test_fit_app, test_physics, test_stages_app,
%   test_project, test_app_shell, test_sources, test_data
%
% See the README for the whole of it, including how to add your own file
% readers, model components and temperature dependences.
