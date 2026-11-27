# Method 3: Use your own ECC signing key

## Introduction

Keep Nokia’s signature verification mechanism while replacing its runtime public key with one you control. Generate a token for the router’s exact `keysrc1` and keep the private signing key off the router. This method and the other methods are alternatives. See the [main tutorial](../README.MD) for prerequisites and recovery.

## Steps


### 1. Read `keysrc1`

On the router:

```shell
cat /tmp/secKeySrc.conf
```

The analyzed unit contained:

```text
keysrc1 = fde2f68c
keysrc2 = 250424
```

Extract just `keysrc1`:

```shell
KEYSRC1="$(sed -n 's/^[[:space:]]*keysrc1[[:space:]]*=[[:space:]]*//p' /tmp/secKeySrc.conf | head -n1)"
printf 'keysrc1=<%s>\n' "$KEYSRC1"
printf 'length=%s\n' "${#KEYSRC1}"
```

For the examined router the expected length is 8.

> [!caution]
> Sign the exact `keysrc1` string. Do not add the `ALCL` GPON vendor prefix and do not append a newline.



### 2. Back up Nokia's original public key

On the router:

```shell
mkdir -p /configs/debug

cp -L /usr/etc/ecc_pub.pem /configs/debug/ecc_pub.nokia-original.pem

sha256sum \
    /usr/etc/ecc_pub.pem \
    /configs/debug/ecc_pub.nokia-original.pem

sync
```

Keep this backup. It is your easiest way to return to the original Password2 verifier.


### 3. Generate your own ECC key pair

On your trusted computer:

```shell
openssl ecparam \
    -name sect131r2 \
    -genkey \
    -noout \
    -out password2_private.pem

openssl ec \
    -in password2_private.pem \
    -pubout \
    -out password2_public.pem

chmod 600 password2_private.pem
```

Inspect the key:

```shell
openssl ec -in password2_private.pem -text -noout
```

You should see:

```text
ASN1 OID: sect131r2
```

> [!caution]
> `password2_private.pem` is now the signing authority for your custom Password2 setup. 
Do not copy it to the router. Keep it on your trusted computer.



### 4. Sign the router's `keysrc1`

Set the same value you read from the router:

```shell
KEYSRC1='fde2f68c'
```

Create a normal OpenSSL ECDSA/SHA-256 signature:

```shell
printf '%s' "$KEYSRC1" |
    openssl dgst \
        -sha256 \
        -sign password2_private.pem \
        -out password2.der
```

OpenSSL writes a normal ASN.1/DER ECDSA signature. Nokia's verifier expects a different binary 
layout, so it cannot be Base64-encoded directly.

### 5. Convert the DER signature into Nokia's token format

The reconstructed decoded Password2 format is:

```text
1 byte       R length
R length     R magnitude bytes
remaining    S magnitude bytes
```

Then the entire byte string is encoded with normal Base64.

Use the included converter:

```shell
python3 password2_token_from_der.py password2.der \
    > password2_token.txt

cat password2_token.txt
```

A valid token is normally around the size of:

```text
EQLuKJNJ6oa6d9WzCCcR5T7UAi1esXlA6gpZXCrX8Qvu+k4=
```

The exact output does not have to match this example. ECDSA signatures can differ 
between signing operations while still being valid.

### 6. Copy the public key and token to the router

Transfer `password2_public.pem` directly to
`/configs/debug/ecc_pub.password2.pem` and `password2_token.txt` to
`/tmp/password2_token.txt` on the router, using your available transfer method.
The public-key destination directory was created in step 2.

Then:

```shell
chmod 644 /configs/debug/ecc_pub.password2.pem

TOKEN="$(cat /tmp/password2_token.txt)"
KEYSRC1="$(sed -n 's/^[[:space:]]*keysrc1[[:space:]]*=[[:space:]]*//p' /tmp/secKeySrc.conf | head -n1)"

printf 'Testing token for keysrc1=%s\n' "$KEYSRC1"
```

### 7. Test your token before replacing the live public key

The stock `sec_cli` exposes an ECC-password verification subcommand.

Run:

```shell
sec_cli eccpwd \
    -s "$KEYSRC1" \
    -d "$TOKEN" \
    -c /configs/debug/ecc_pub.password2.pem

echo "rc=$?"
```

A return code of `0` means your public key/token pair is accepted by the stock verifier.

Do not continue until this test succeeds.

### 8. Temporarily replace the live public key

On this firmware, `/` is a RAM-backed overlay over the read-only stock squashfs. 
Therefore, this copy is temporary until reboot:

```shell
cp /configs/debug/ecc_pub.password2.pem /usr/etc/ecc_pub.pem
chmod 644 /usr/etc/ecc_pub.pem
```

Now return to the Quagga UART prompt and run:

```text
Cortina# shell
Password2:
```

Paste the Base64 token from `password2_token.txt`.

A successful token should enter the Linux shell.

### 9. Make your key persistent

The custom public key is already stored at
`/configs/debug/ecc_pub.password2.pem`. The remaining step is to have startup
copy it into the runtime path after each reboot.

Set up the [startup script system](../../setup-startup-script-system/README.md), then transfer [10-password2-key.sh](10-password2-key.sh) to `/configs/debug/startup-scripts/10-password2-key.sh`. Do not overwrite an existing task. Inspect the transferred file and check it before rebooting:

```sh
cat /configs/debug/startup-scripts/10-password2-key.sh
sh -n /configs/debug/startup-scripts/10-password2-key.sh
chmod 600 /configs/debug/startup-scripts/10-password2-key.sh
sync
```

After confirming the task and keeping an independent access route, reboot. The dispatcher invokes readable `.sh` tasks with `sh`; no execute bit is required.

After reboot, verify:

```shell
sha256sum \
    /usr/etc/ecc_pub.pem \
    /configs/debug/ecc_pub.password2.pem
```

The hashes should match.

### 10. Generate a new token whenever needed

You do not need to generate a new key pair every time.

Keep:

```text
password2_private.pem
password2_public.pem
```

and sign the current `keysrc1`:

```shell
KEYSRC1='YOUR_CURRENT_KEYSRC1'

printf '%s' "$KEYSRC1" |
    openssl dgst \
        -sha256 \
        -sign password2_private.pem \
        -out password2.der

python3 password2_token_from_der.py password2.der
```

If `keysrc1` changes, the old token will no longer verify, but the same custom key 
pair can be used to sign the new value.

---


## Restoring Nokia's original Password2 key

If you kept the backup:

```shell
cp /configs/debug/ecc_pub.nokia-original.pem \
   /usr/etc/ecc_pub.pem

chmod 644 /usr/etc/ecc_pub.pem
```

For a permanent restore, rename only the key task so the dispatcher no longer runs it, then reboot:

```sh
mv /configs/debug/startup-scripts/10-password2-key.sh /configs/debug/startup-scripts/10-password2-key.disabled
sync
reboot
```

The stock squashfs copy will be visible again after reboot when nothing overlays it.

---

