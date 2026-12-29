%% RamanSuite
% *An application for fitting Raman spectra and following them across a series.*
%
% Version 1.2.0, 2026
%
% Shubham Farswan and Dr. Kaushik Sen
%
% Q^2 group, Department of Physics, Indian Institute of Technology Delhi
%
%
%% What it is for
% RamanSuite is built for Raman spectroscopy: read a folder of spectra,
% correct them for the instrument, fit a lineshape model to every one of
% them, follow each mode across the series, and fit the temperature
% dependence that comes out of it.
%
% A temperature series, a line scan, a map and a kinetics run are the same
% object internally; what distinguishes them is which column exists in the
% metadata table. The same six stages handle all of them.
%
%
%% Disclaimer
% *Results are for guidance.* Fitted parameters, their errors and any
% physical quantity derived from them should be checked independently
% before they are relied on or published. Correlated parameters, an
% over-parameterised model and a background that absorbs the signal will
% all still give a high R^2, so a good number is not on its own evidence
% that the model is right.
%
% This version covers the analysis described in this guide. A fuller
% fitting suite is planned for a future release.
%
%
%% Starting it
% From the Apps toolstrip, click RamanSuite. From a source tree:
%
%  >> RamanSuite          % sets the path and opens the window
%
% The window has a rail down the left with six stages. Work down it. Each
% stage leaves its output where the next one picks it up, and the footer
% says what has just happened and where anything written went.
%
%
%% 1  Data
% Point it at a folder and press *Scan folder*. Every file matching the
% pattern is read, and the metadata rules pull variables such as temperature
% out of the file names.
%
% * Check the metadata table. Every cell is editable if a name was misread.
% * Untick a row to leave that spectrum out.
% * *Metadata rules...* edits the patterns; *Measurement conditions...*
%   records what was the same for every file.
%
%
%% 2  Correct
% Five optional steps, in pipeline order: dark subtraction, wavenumber
% calibration against a standard, instrument response, the Bose thermal
% factor, and normalisation. Tick what the measurement needs and skip the
% rest. Each has its own Apply and Save and writes its own folder with the
% settings that produced it.
%
% The Bose correction needs a temperature for every spectrum. Divide the
% thermal population out before comparing intensities between temperatures.
%
%
%% 3  Fit
% Build a model and fit it.
%
% * *Auto-model* finds the peaks and proposes a model.
% * Or pick a lineshape and press *Add peak*, then a background.
% * Tick *click adds a peak* to place peaks by clicking the plot.
% * Select a parameter row to highlight its term and drag its bounds.
% * *Fit this spectrum* (F5), then *Fit all* for the whole series.
%
% Lineshapes available include Lorentzian, Gaussian, Voigt, pseudo-Voigt and
% Fano, with several backgrounds and continua. *New component...* takes a
% formula you type and adds it to the library permanently.
%
%
%% 4  Peaks
% Turn the batch fit into one row per peak per spectrum and follow each peak
% across the series. Flags mark jumps in centre, implausible errors and bad
% fits. A flag never drops a point: it marks it, and you decide.
%
%
%% 5  Physics
% Fit the temperature dependence of what stage 4 produced: Klemens
% anharmonic decay, an order parameter, integrated spectral weight, or a
% trend you write yourself. The same fitting engine as a spectrum fit, so
% every parameter comes back with a standard error, a confidence interval
% and a correlation matrix.
%
% Read the correlations before believing two parameters. A shift fit in
% which w0 and the anharmonic coefficient are correlated at 0.999 has
% determined one number, not two.
%
%
%% 6  Figures
% Pick a recipe, press *Draw*, then *Export*. The image, the CSV of the
% numbers behind it and a note of what produced it are written together, so
% a figure can always be traced back to the data and the settings.
%
%
%% Projects
% *File > New project* sets a folder for output. Everything then goes into a
% fixed structure: raw data, each correction step, the fits, the physics,
% the figures and a report, with a settings file beside every folder saying
% what produced its contents. Reopening the project puts those settings back
% in the boxes.
%
% Nothing is silently overwritten. Saving over earlier output asks first,
% and archiving moves the old contents into a dated folder rather than
% deleting them.
%
%
%% Driving it from the command line
% Every button calls a function you can call yourself, and the result is
% always an ordinary object you can pull back out:
%
%  S = raman.io.scanFolder(folder);
%  S = S.sortBy("Temperature");
%  S = raman.correct.boseCorrect(S);
%  M = raman.fit.autoModel(S.get(1));
%  F = raman.fit.fitSet(S, M);
%  K = raman.peaks.track(F);
%  R = raman.physics.anharmonic(K, "p1", "Centre");
%
% The window itself is drivable the same way, which is how it is tested:
%
%  app = RamanApp;
%  app.Ctrl.folder.Value = "D:\data";
%  app.doScan();
%  S = app.Working;
%
%
%% Getting help
% *Help > Reference* opens the full reference documentation. *Help > About*
% reports the version, how many components and readers are registered, and
% where the application is installed.
%
% Please report anything that looks wrong, and say what data produced it.
%
%
%% Credits
% Shubham Farswan and Dr. Kaushik Sen
%
% Q^2 group, Department of Physics, Indian Institute of Technology Delhi
%
% RamanSuite version 1.2.0, 2026.
