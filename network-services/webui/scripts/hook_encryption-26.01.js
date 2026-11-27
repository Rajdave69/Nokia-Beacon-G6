
/*
 * Nokia Beacon G6 HomeOS 26.01
 * Capture encrypted POST payloads before AES-CBC encryption.
 *
 * Based on the actual firmware's crypto_page.js.
 */

(() => {
    const cbc = window.sjcl?.mode?.cbc;
    const codec = window.sjcl?.codec?.utf8String;

    if (typeof cbc?.encrypt !== "function" ||
        typeof codec?.fromBits !== "function") {
        console.error("SJCL AES-CBC not available on this page.");
        return;
    }

    if (window.__restoreG6Capture) {
        console.warn("Capture already installed.");
        return;
    }

    const original = cbc.encrypt;

    cbc.encrypt = function (prf, plaintextBits, iv, ...rest) {
        try {
            const plaintext = codec.fromBits(plaintextBits);

            console.group("G6 PRE-ENCRYPTION POST");
            console.log(plaintext);
            console.groupEnd();
        } catch (error) {
            console.warn("Plaintext decoding failed:", error);
        }

        return original.apply(this, [prf, plaintextBits, iv, ...rest]);
    };

    if (cbc.encrypt === original) {
        console.error("Encryption hook could not be installed.");
        return;
    }

    window.__restoreG6Capture = () => {
        cbc.encrypt = original;
        delete window.__restoreG6Capture;
        console.log("G6 plaintext capture removed.");
    };

    console.log("G6 26.01 plaintext capture installed.");
    console.log("Perform a WebUI POST action to capture its plaintext.");
})();
