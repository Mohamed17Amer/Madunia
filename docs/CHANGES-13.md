# v7 — sign-in server (device binding + server-side PIN)

Decision (Dec 31): accounts without PIN stay PIN-free on their own devices; a new device needs a
6-digit code from the manager (or from the user's old phone). Switch account stays.

## How it works
- `functions/` (Cloud Functions, europe-west1, Node 22): `madLogin` checks the account, the PIN
  (scrypt hash on the server) or the device, then returns a custom token whose **uid is the user id**.
  `madIssueDeviceCode`, `madResetDevices`, `madCheckPin`, `madSetPin`, `madRemovePin`, `madResetPin`.
- Each install has a random device id + secret in the Keychain/Keystore (`DeviceIdentity`).
- First device after the update is trusted automatically (migration); the next one needs a code.
- PINs made by older versions (Firebase email accounts) move to the server the first time the user
  signs in with that PIN.
- Private data: `userAuth/`, `authState/`, `devices/`, `deviceCodes/` — no client access (rules).
- 5 wrong PINs/codes → 5 minutes lock, on the server.
- If the functions are not deployed or fail with `internal`, the app falls back to the old sign-in,
  so nobody is locked out during the rollout.

## One-time setup (Cloud Shell)
The functions run as `madunia-functions@mdunia-4de29.iam.gserviceaccount.com` (the default compute
account does not exist in this project): Cloud Datastore User + Service Account Token Creator on itself.
The deploy account `github-deploy@` has Cloud Functions Admin, Cloud Run Admin, Cloud Build Editor,
Artifact Registry Administrator, Service Usage Admin, Service Account User.
Backups: weekly (Friday), kept 4 weeks — schedule created 31 Dec.

## UI
- Login / switch: asks for the device code when needed (same dialog as the PIN).
- Security page: "Code for a new device", "Sign out other devices".
- Resident page (manager): "Code for a new device" for residents without PIN.

## Version
7.0.0+70. New package: `cloud_functions`.

## Not done yet (next round)
- Firestore rules per apartment/role using `request.auth.uid` (stage 2). The data is still readable
  by any signed-in session until then.
- Not tried on a phone. Functions unit tests (node --test) pass; Flutter: CI.
