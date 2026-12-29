# Privacy

The RamanSuite add-on runs inside MATLAB on your computer. No account, no tracking.

## Kept on your computer

* **Projects**: in the folders you choose.
* **Settings**: in MATLAB's preferences (`prefdir`), group `RamanSuite`.
* **Recovery backups**: in `prefdir/RamanSuite/recovery`.

## Goes online

Only when you click:

* **Check for updates**: asks GitHub for the newest release of this repository.
* **Report a problem**: opens an issue page in your browser; nothing is sent until you press Submit.
* **Home page**: opens this repository.

## Remove everything

Uninstall in MATLAB (**Add-Ons > Manage Add-Ons**), then `rmpref('RamanSuite')` and delete
`prefdir/RamanSuite`. Projects are your own folders and are kept.
