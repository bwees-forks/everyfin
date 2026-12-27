# The keys of Apple

What it takes for Everyfin to get to TestFlight, and later to Apple's shop, for iPhone, iPad and Apple TV. The first two parts are for the owner of the account at Apple, the rest is for whoever makes the builds. Until all of it is there, everything else goes on as before: the file for iPhones on GitHub has no signature, and a build never asks for a key.

## What only you can do

Everything is at [App Store Connect](https://appstoreconnect.apple.com), once Apple has let you in.

1. **Agree.** When a message about an agreement is at the top, open it and agree. Without that nothing else works.
2. **Ask for the API.** **Users and Access**, then **Integrations**, then **Request Access**. Tick the box and press **Submit**. Apple looks at each request by itself, so this can take a while.
3. **Make two keys** on the same page, under **Team Keys**, with **Generate API Key**, and with the **+** for the second one. Put each of them into Infisical right away, as the next part says.

   | Name | Access | For |
   | --- | --- | --- |
   | `setup` | Admin | Making the certificate, and handing a build to people who test it. It can do nearly everything, so it is never on GitHub |
   | `github` | Developer | Sending builds. It can hand none to others and put none into the shop |

   Then say that the keys are there. We make the rest with `setup`.
4. **Make the app**, once we say that its ID is registered. No key can do this. **Apps**, the **+**, **New App**: tick iOS and tvOS, name `Everyfin`, language English, bundle ID `org.everyfin`, SKU `everyfin`, Full Access. If the name is taken, it says so here.

   **Not in France at first,** as decided on 27 December 2026, because France alone [wants a declaration about encryption](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/). So when the app is offered in the shop: the app, **Pricing and Availability**, **App Availability**, [**Set Up Availability**](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store/), **Specific Countries or Regions**, and tick all of them but France. Both `Info.plist` files say that Apple needs no papers about encryption, and that is only right without France. TestFlight needs nothing for this: Apple wants that paper only from an app that is on the App Store in France.

You have nothing to do on GitHub.

## How a key gets into Infisical

Apple gives out the file of a key **only once**, and keeps no copy. It is a short text, so it can go straight from your browser to Infisical:

1. Open Infisical in a second tab first, at the project that has `ANDROID_KEYSTORE` already.
2. Press **Download** beside the key at Apple. The file is called `AuthKey_`, the ID of the key, and `.p8`.
3. Open it with a text editor. Copy all of it, with the lines `BEGIN PRIVATE KEY` and `END PRIVATE KEY`.
4. Paste it into Infisical as the value of a new secret with the name below, and save it.
5. Copy the two IDs from the page at Apple in the same way. They are no secrets, but this way nobody has to type them.
6. Load the page in Infisical anew and see that the secret is there. Then delete the file, empty the trash, and copy something else.

| New secret in Infisical | What goes in |
| --- | --- |
| `APPLE_SETUP_KEY` | The file of `setup` |
| `APPLE_SETUP_KEY_ID` | **Key ID** in the line of `setup` |
| `APPLE_UPLOAD_KEY` | The file of `github` |
| `APPLE_UPLOAD_KEY_ID` | **Key ID** in the line of `github` |
| `APPLE_ISSUER_ID` | **Issuer ID** above the list, the same for both |

**Never put the file or its text into a chat,** also not one with an assistant, nor into a mail, a picture of the screen, or a command in a terminal: all of these keep what they were given. "They are in Infisical" is all that anybody needs to hear.

**When a file is lost, or somebody may have seen it:** on the page with the keys press **Edit**, choose the key, **Revoke Key**, and make a new one. That costs nothing, and no app that anybody has stops working.

## What we make with it

Once, and again every year, because the certificate and what comes with it end after one. A build says so when that has happened. It was done for the first time on 27 December 2026, and that certificate is good until 27 December 2027. It takes an empty folder outside of this repository, and `APPLE_SETUP_KEY`, `APPLE_SETUP_KEY_ID` and `APPLE_ISSUER_ID`, either in the environment, where `infisical run` puts them, or as files with these names in that folder.

1. See what Apple has already. This changes nothing, and says when an agreement is missing:

   ```sh
   tool/toolchain/make_apple_keys.py --look <folder>
   ```
2. Make the rest:

   ```sh
   tool/toolchain/make_apple_keys.py <folder>
   ```

   It registers `org.everyfin` for all systems of Apple and makes the certificate and a profile each for iOS and tvOS. When it stops halfway it says why, and goes on when it is run again with the same folder. It takes nothing away at Apple. So when there is a certificate already whose key is not in the folder, it stops. If that key is lost, the owner has to [revoke the certificate](https://developer.apple.com/account/resources/certificates/list) first. Apps in the shop [stay there](https://developer.apple.com/help/account/certificates/certificates-overview/).
3. Put four more secrets into Infisical, and seven into the environment `release` on GitHub. `gh secret set <name> --env release <file` reads a value without showing it.

   | Secret | What goes in | On GitHub |
   | --- | --- | --- |
   | `APPLE_CERTIFICATE` | `distribution.p12` in base64 | yes |
   | `APPLE_CERTIFICATE_PASSWORD` | `password` | yes |
   | `APPLE_PROFILE_IOS` | `ios.mobileprovision` in base64 | yes |
   | `APPLE_PROFILE_TVOS` | `tvos.mobileprovision` in base64 | yes |
   | `APPLE_UPLOAD_KEY`, `APPLE_UPLOAD_KEY_ID`, `APPLE_ISSUER_ID` | As above | yes |
   | `APPLE_SETUP_KEY`, `APPLE_SETUP_KEY_ID` | As above | **no** |
4. Delete the folder. The key of the certificate was made in there, and is now only in Infisical and on GitHub.

## Sending a build

On GitHub: **Actions**, **testflight**, **Run workflow**, from `main`. It builds what goes to the shop, signs it, sends it, and waits up to half an hour for what Apple finds. When it ends well, the build is there to be tried. Without the keys it stops at once and says so. It does nothing for anybody but the owner of the repository, also when somebody else starts one of the owner's runs again.

The first time, make a group for yourself at App Store Connect: the app, **TestFlight**, the **+** beside **Internal Testing**, with **Enable automatic distribution** ticked. Invite yourself, and open TestFlight on the device. From then on each build is there by itself, for 90 days. Such a group takes no review.

- **When Apple says that the key may not send anything:** Apple gives the role Developer the right to send builds, but we could not find out whether that also holds in the account of a single person. If not, the key `github` has to be made anew as App Manager. That role could also put the app into the shop, so it is for the owner to decide.
- **When it says that Apple has not said anything yet:** as a rule the build was sent, and Apple is only slow. It goes on without us, and tells you in a mail. Look under **TestFlight** before you send it again.
- **When it says that the build is there already:** Apple takes no number twice. It needs a newer commit, see [Releases](design.md#releases).

## Building it on a Mac of one's own

The folder from above is all it takes. `tool/toolchain/sign_apple.sh` says what has to be in it.

```sh
FOR_SHOPS=yes APPLE_KEYS=<folder> tool/build_ios.sh
FOR_SHOPS=yes APPLE_KEYS=<folder> tool/build_tvos.sh
```

The certificate goes into a keychain of its own for as long as signing takes. The keychains of whoever uses that Mac stay as they are. All of it can be tried without an account:

```sh
tool/toolchain/try_apple_keys.py <new folder>
TRY_SIGNING=yes FOR_SHOPS=yes APPLE_KEYS=<new folder> tool/build_ios.sh
```

No device and no shop takes what comes of that.
