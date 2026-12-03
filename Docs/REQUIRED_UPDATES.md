# Required updates

Amidst checks [minimum-builds.json](minimum-builds.json) at launch and when returning to the foreground. The values are build numbers. Zero leaves all versions eligible. Raise a minimum only for a breaking change and only after the replacement is available to everyone on that channel. The iOS minimum covers the App Store, TestFlight and sideload builds. Verify availability on all three before raising it. Android has separate values for Play and GitHub.

The app remembers the last valid result when the check is offline. A device that has never fetched the policy can continue offline. Builds published before the feature do not enforce it. This is an app UI gate. It does not enforce protocol compatibility on the server.
