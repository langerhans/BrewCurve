<!-- Notes for the next release, grouped by platform (iOS, Android, Web) with "• " lines. scripts/release-notes.sh
     uses this file for the release whose commits change it; otherwise the notes come from the feat/fix/perf commit
     subjects. Write a line under every platform it applies to: a line that is the same for several platforms is
     shown once ("iOS & Android", "All platforms"), so identical lines are never repeated. -->
iOS
• Choosing another scale or pressure sensor connects to the new one instead of going back to the old one
• Sending a recipe to GaggiMate over shaky Wi-Fi no longer leaves the profile there twice

Android
• Fixes a crash at launch with a paired BOOKOO pressure sensor, and the sensor stays paired when you switch it off and on
• You can search for another scale while the app still waits for the last one
• Scale and pressure sensor come back after Bluetooth was switched off and on
• Decent DE1: the timer starts and stops with the shot
• La Marzocco: the scale and "Start shot" start the timer, and a dropped connection comes back more reliably
• Espresso without auto stop: a sound tells you when the yield is reached
• Shots are saved with the temperature and pressure the machine was set to
• Sending a recipe to GaggiMate over shaky Wi-Fi no longer leaves the profile there twice
• Editing a brew: "None" removes grinder, brewer or filter, and a new date keeps the time
• Days off roast change at midnight, as on iPhone
• Beanconqueror import: espresso machines, the yield in the cup and TDS readings come along
• A Git sync keeps the milk weight and favorites set on iPhone

Web
• No changes in this release
