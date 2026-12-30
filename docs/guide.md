# Using Lopix Keyring

Lopix Keyring stores passwords for apps that use the Linux Secret Service.
Open **Settings → System → Privacy** and scroll to **Keyring** to see which
service is handling requests.

> **Preview** — Use a disposable account and sample passwords only.
> While a keyring is unlocked, other apps in the same user session can read
> its items. Cancel prompts you did not expect.

## Set up your first keyring

1. Check **Active provider**. Lopix gives priority to an existing service,
   including one that starts on demand. If another provider is listed, use
   its own tools to manage passwords. Switching providers leaves items with
   the service that saved them.
2. If needed, turn on **Use Lopix Keyring at next login** and sign out and
   back in. This preference takes effect at the next login.
3. When Lopix offers **Create a keyring**, choose **Set up**. Enter the
   new passphrase twice and choose **Create keyring**.
4. Check that the status says **Lopix Keyring is unlocked.** You can try
   **Lock**, then **Unlock**, to confirm you remember the passphrase before
   saving anything.

## Choose when to unlock

By default, a supported password sign-in can open your existing login
keyring if the two passwords match. This requires the login integration
package and a supported SDDM or greetd configuration. Other keyrings stay
locked. If you prefer to enter the passphrase yourself, turn off **Unlock
Lopix Keyring at login**.

If the keyring stays locked after sign-in, choose **Unlock**. Passwordless
sign-in, a different login manager or a different passphrase can all leave
it locked. After a change to your Linux account password, use the **old
keyring passphrase** to unlock it. Choose **Change** to set a new one.

Keep **Lock Lopix Keyring with the screen** enabled. Turning it off lets
apps keep reading unlocked items while the screen is locked. Suspending
the computer or switching users still locks the keyring. Unlocking the
screen does not repeat the initial sign-in.

## Inspect or remove an item

Choose **Show** beside **Saved items** while the keyring is unlocked.
The list displays labels only. Choose **Remove…** beside a label, then
**Back** to keep the item or **Delete** to remove it permanently. This
removes the saved copy. It does not change the password at the service.

## Troubleshooting

- **An app sometimes fails to save or retrieve an item.** This can happen
  with the GnuTLS build of libsecret 0.21.7 on Fedora 44. Check whether
  your distribution provides libsecret 0.21.8 or later, or a package with
  the corresponding fix.
- **Forgotten passphrase.** Resetting your Linux password cannot recover
  the saved items. Older backups still require their original passphrase.
- **Damaged file or unconfirmed change.** Keep the current encrypted file
  and any archives. Check the status again before retrying. The default
  folder is `~/.local/share/lopix/keyring/`, or `$XDG_DATA_HOME/lopix/keyring/`
  with a custom data location. Keep these files private.
- **Starting fresh.** Hide the item list, choose **Start over…**, enter a
  new passphrase and review **Archive and replace** carefully. This archives
  **all saved keyrings** together and replaces them with one empty keyring.
  The archive stays encrypted and still needs the original passphrases.
