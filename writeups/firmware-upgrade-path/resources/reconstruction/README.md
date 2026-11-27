# Reconstructing a captured G6 firmware component

The offline helper repairs a truncated Nokia `rootfs` record from the corresponding updated NAND bank. It preserves captured bytes, maps UBI logical volumes, replaces the missing dynamic-volume tail, restores the captured image's EC-header template and requires the **original captured component MD5** before writing output. It does not flash, sign firmware or reuse another release's signature.

```sh
python reconstruct-g6-upgrade.py --capture CAPTURE.bin --bank UPDATED_BANK.bin --out NEW_OUTPUT
```

An optional complete inner record sequence can be generated with `--image-info-template REFERENCE_IMAGE_INFO --buildinfo CAPTURED_BUILDINFO`. Its metadata is explicitly regenerated, not recovered. The helper names it `inner-firmware-REGENERATED-METADATA-NO-SIGNATURE.bin`. This is not the original signed upgrade download and is not a stock WebUI installer.

Outputs include the repaired original-checksum root component, its complete UBI body and used FIT/Linux/Wi-Fi volume images. The private report retains input paths and byte provenance; input paths can identify devices, so do not publish that report unchanged.

The helper supports the inspected G6 layout: 256 KiB PEBs, captured layout table and at least one original dynamic-volume header, the complete known image prefix, and a missing dynamic-volume tail. Missing static FIT blocks, a different layout, corruption, incorrect input bank or failure of the original checksum are rejected. Source and candidate data stay local; no vendor updater is invoked.

`verify-against-reference.py` takes `--inner`, `--bank`, `--buildinfo` and `--report` arguments. It checks two truncation cases against an independently preserved genuine image, including complete byte equality of the recreated inner file. It also checks rejection of a modified capture, modified missing-tail data and a changed expected digest. No device or network access is used by those tests.

A complete original signed download additionally needs its original outer records. In the examined reference, the PKCS#7 signature authenticates a SHA-256 digest of the inner image plus the customized-version XML. A signature from another release cannot authenticate regenerated content. If the original signature is missing, preserve that limitation rather than appending a borrowed signature or describing the output as an official signed package.
