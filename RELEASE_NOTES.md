<!-- Notes for the next release, grouped by platform (iOS, Android, Web) with "• " lines. scripts/release-notes.sh
     uses this file for the release whose commits change it; otherwise the notes come from the feat/fix/perf commit
     subjects. Write a line under every platform it applies to: a line that is the same for several platforms is
     shown once ("iOS & Android", "All platforms"), so identical lines are never repeated. -->
Android
• Every version now carries the same signature, so updates install over the app again, in the app too
• Once only, coming from 3.3.0 or older: export a backup, check that the file is there, uninstall BrewCurve, install this version and import the backup
• Export backup saves a file where you want it, also with many photos and curves
• Notifications show the BrewCurve carafe instead of a generic symbol
