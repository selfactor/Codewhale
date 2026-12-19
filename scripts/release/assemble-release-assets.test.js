#!/usr/bin/env node

const assert = require("node:assert/strict");
const { execFileSync, spawnSync } = require("node:child_process");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const {
  allReleaseAssetNames,
  BUNDLE_ASSET_NAMES,
  BUNDLE_CHECKSUM_MANIFEST,
  CHECKSUM_MANIFEST,
  checksummedReleaseAssetNames,
} = require("../../npm/stui/scripts/artifacts");
const {
  assemble,
  parseChecksumManifest,
  verifyAssetDirectory,
  windowsLauncherContents,
} = require("./assemble-release-assets");

const repoRoot = path.resolve(__dirname, "..", "..");

function toCrlf(text) {
  return text.replace(/\r\n/g, "\n").replace(/\n/g, "\r\n");
}

function sha256(filePath) {
  return crypto.createHash("sha256").update(fs.readFileSync(filePath)).digest("hex");
}

function createBundleInputs(input) {
  fs.mkdirSync(input, { recursive: true });
  for (const name of allReleaseAssetNames().filter((asset) =>
    /^(stui|codew)-(linux|android|ohos|macos|windows)-/.test(asset) &&
    !asset.endsWith(".tar.gz") &&
    !asset.endsWith(".zip"),
  )) {
    const artifactDirectory = path.join(input, name);
    fs.mkdirSync(artifactDirectory, { recursive: true });
    // GitHub's artifact transport normalizes regular files to 0644. The
    // bundler must restore executable modes for non-Windows archives.
    fs.writeFileSync(path.join(artifactDirectory, name), `fixture:${name}\n`, { mode: 0o644 });
  }
}

function runBundle(input, output, sourceDateEpoch) {
  const env = { ...process.env };
  if (sourceDateEpoch === undefined) {
    delete env.SOURCE_DATE_EPOCH;
  } else {
    env.SOURCE_DATE_EPOCH = sourceDateEpoch;
  }
  return spawnSync(
    "bash",
    [path.join(repoRoot, "scripts/release/create-release-bundles.sh"), input, output],
    { cwd: repoRoot, encoding: "utf8", env },
  );
}

function makeIntermediateArtifacts(root) {
  const generated = new Set(["stui.bat", CHECKSUM_MANIFEST]);
  const copied = allReleaseAssetNames().filter((name) => !generated.has(name));
  for (const name of copied) {
    if (name === BUNDLE_CHECKSUM_MANIFEST) {
      continue;
    }
    const artifactDirectory = BUNDLE_ASSET_NAMES.includes(name)
      ? path.join(root, "stui-bundles")
      : path.join(root, name);
    fs.mkdirSync(artifactDirectory, { recursive: true });
    fs.writeFileSync(path.join(artifactDirectory, name), `fixture:${name}\n`);
  }

  const bundleManifestDirectory = path.join(root, "stui-bundles");
  fs.mkdirSync(bundleManifestDirectory, { recursive: true });
  const rows = BUNDLE_ASSET_NAMES.map((name) => {
    const matches = fs
      .readdirSync(root, { recursive: true })
      .map((entry) => path.join(root, entry))
      .filter((entry) => path.basename(entry) === name && fs.statSync(entry).isFile());
    assert.equal(matches.length, 1, `fixture should contain one ${name}`);
    return `${sha256(matches[0])}  ${name}`;
  }).sort();
  fs.writeFileSync(
    path.join(bundleManifestDirectory, BUNDLE_CHECKSUM_MANIFEST),
    `${rows.join("\n")}\n`,
  );
}

test("authoritative release inventory contains eight targets and 38 bridge assets", () => {
  const assets = allReleaseAssetNames();
  assert.equal(assets.length, 38);
  assert.equal(checksummedReleaseAssetNames().length, 37);
  for (const required of [
    "stui-android-arm64",
    "codew-android-arm64",
    "stui-ohos-arm64",
    "codew-ohos-arm64",
    "stui-ohos-arm64.tar.gz",
    "stui-tui-ohos-arm64",
    "stui-windows-arm64.exe",
    "codew-windows-arm64.exe",
    "stui-windows-arm64.zip",
    "stui-tui-android-arm64",
    "stui-tui-windows-arm64.exe",
    "StuiSetup.exe",
  ]) {
    assert.ok(assets.includes(required), `missing ${required}`);
  }
});

test("NSIS installer ships the Windows Terminal launcher and Start Menu shortcut", () => {
  const nsi = fs.readFileSync(path.join(repoRoot, "scripts/installer/stui.nsi"), "utf8");
  const bat = fs.readFileSync(path.join(repoRoot, "scripts/installer/stui.bat"), "utf8");

  assert.match(nsi, /^\s*File "stui\.bat"\s*$/m);
  assert.match(
    nsi,
    /CreateShortCut "\$SMPROGRAMS\\\$\{PRODUCT_NAME\}\\\$\{PRODUCT_NAME\}\.lnk" "\$INSTDIR\\bin\\stui\.bat"/,
  );
  assert.match(
    nsi,
    /^\s*!insertmacro RemoveOwnedFile "\$INSTDIR\\bin\\stui\.bat"\s*$/m,
  );
  assert.match(
    nsi,
    /^\s*!insertmacro RemoveOwnedFile "\$SMPROGRAMS\\\$\{PRODUCT_NAME\}\\\$\{PRODUCT_NAME\}\.lnk"\s*$/m,
  );
  assert.match(
    nsi,
    /^\s*!insertmacro RemoveOwnedDir "\$SMPROGRAMS\\\$\{PRODUCT_NAME\}"\s*$/m,
  );

  const batNormalized = bat.replace(/\r\n/g, "\n");
  assert.match(batNormalized, /where wt >nul 2>nul/);
  assert.match(batNormalized, /wt --title Selfactor TUI cmd \/k "%~dp0stui\.exe"/);
  assert.match(batNormalized, /"%~dp0stui\.exe"/);
  assert.doesNotMatch(batNormalized, /stui-windows-x64\.exe/);
  assert.ok(
    batNormalized.startsWith("@echo off\n"),
    "installer launcher must start with @echo off",
  );
  assert.match(
    windowsLauncherContents(),
    /\r\n/,
    "the GitHub/npm stui.bat asset must be generated with CRLF",
  );
});

test("assembly creates and verifies the exact release asset directory", async () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "stui-asset-assembly-"));
  const input = path.join(tempRoot, "input");
  const output = path.join(tempRoot, "output");
  try {
    fs.mkdirSync(input, { recursive: true });
    makeIntermediateArtifacts(input);
    await assemble(input, output);
    await assert.doesNotReject(() => verifyAssetDirectory(output));

    assert.deepEqual(
      fs.readdirSync(output).sort(),
      [...allReleaseAssetNames()].sort(),
    );
    assert.equal(
      fs.readFileSync(path.join(output, "stui.bat"), "utf8"),
      windowsLauncherContents(),
    );

    const checksums = parseChecksumManifest(
      fs.readFileSync(path.join(output, CHECKSUM_MANIFEST), "utf8"),
      CHECKSUM_MANIFEST,
    );
    assert.deepEqual([...checksums.keys()].sort(), [...checksummedReleaseAssetNames()].sort());
  } finally {
    fs.rmSync(tempRoot, { force: true, recursive: true });
  }
});

test("bundle helper emits reproducible timestamped tar and zip archives from paths with spaces", () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "stui-bundle-assembly-"));
  const input = path.join(tempRoot, "input artifacts with spaces");
  const output = path.join(tempRoot, "output bundles with spaces");
  const repeatedOutput = path.join(tempRoot, "output bundles repeated with spaces");
  const sourceDateEpoch = "1700000000";
  try {
    createBundleInputs(input);
    assert.equal(runBundle(input, output, sourceDateEpoch).status, 0);
    assert.equal(runBundle(input, repeatedOutput, sourceDateEpoch).status, 0);
    assert.deepEqual(
      fs.readdirSync(output).sort(),
      [...BUNDLE_ASSET_NAMES, BUNDLE_CHECKSUM_MANIFEST].sort(),
    );
    const checksums = parseChecksumManifest(
      fs.readFileSync(path.join(output, BUNDLE_CHECKSUM_MANIFEST), "utf8"),
      BUNDLE_CHECKSUM_MANIFEST,
    );
    for (const name of BUNDLE_ASSET_NAMES) {
      assert.equal(checksums.get(name), sha256(path.join(output, name)));
      assert.deepEqual(
        fs.readFileSync(path.join(output, name)),
        fs.readFileSync(path.join(repeatedOutput, name)),
        `${name} should be byte-reproducible for identical inputs`,
      );
    }
    assert.deepEqual(
      fs.readFileSync(path.join(output, BUNDLE_CHECKSUM_MANIFEST)),
      fs.readFileSync(path.join(repeatedOutput, BUNDLE_CHECKSUM_MANIFEST)),
      "bundle checksum manifest should be reproducible",
    );

    const noticeFiles = ["LICENSE", "THIRD_PARTY_NOTICES.md", "docs/THIRD_PARTY_NOTICES.md"];
    const noticeEntries = (stem) => ["", "docs/", ...noticeFiles].map((entry) => stem + "/stui-notices/" + entry);
    const linuxEntries = execFileSync(
      "tar",
      ["-tzf", path.join(output, "stui-linux-x64.tar.gz")],
      { encoding: "utf8" },
    ).trim().split("\n").sort();
    assert.deepEqual(linuxEntries, [
      "stui-linux-x64/",
      ...noticeEntries("stui-linux-x64"),
      "stui-linux-x64/codew",
      "stui-linux-x64/stui",
      "stui-linux-x64/install.sh",
    ].sort());
    const extracted = path.join(tempRoot, "tar extracted");
    fs.mkdirSync(extracted);
    execFileSync(
      "tar",
      ["-xzf", path.join(output, "stui-linux-x64.tar.gz"), "-C", extracted],
      { stdio: "pipe" },
    );
    for (const entry of ["stui", "codew", "install.sh"]) {
      const mode = fs.statSync(path.join(extracted, "stui-linux-x64", entry)).mode & 0o777;
      assert.equal(mode, 0o755, `${entry} should remain executable after artifact transport`);
      assert.equal(
        Math.trunc(fs.statSync(path.join(extracted, "stui-linux-x64", entry)).mtimeMs / 1000),
        Number(sourceDateEpoch),
        `${entry} should retain the source commit timestamp`,
      );
    }
    for (const file of noticeFiles) {
      assert.deepEqual(fs.readFileSync(path.join(extracted, "stui-linux-x64/stui-notices", file)), fs.readFileSync(path.join(repoRoot, file)));
    }
    const expectedLauncher = toCrlf(
      fs.readFileSync(path.join(repoRoot, "scripts/installer/stui.bat"), "utf8"),
    );
    const expectedInstallBat = toCrlf(
      fs.readFileSync(path.join(repoRoot, "scripts/release/install.bat"), "utf8"),
    );
    const zipListing = (name) =>
      execFileSync("unzip", ["-Z1", path.join(output, name)], { encoding: "utf8" })
        .trim()
        .split("\n")
        .sort();
    const zipFile = (archive, inner) =>
      execFileSync("unzip", ["-p", path.join(output, archive), inner]);

    assert.deepEqual(zipListing("stui-windows-x64.zip"), [
      "stui-windows-x64/",
      ...noticeEntries("stui-windows-x64"),
      "stui-windows-x64/codew.exe",
      "stui-windows-x64/stui.bat",
      "stui-windows-x64/stui.exe",
      "stui-windows-x64/install.bat",
      "stui-windows-x64/install.ps1",
    ].sort());
    assert.deepEqual(zipListing("stui-windows-arm64.zip"), [
      "stui-windows-arm64/",
      ...noticeEntries("stui-windows-arm64"),
      "stui-windows-arm64/codew.exe",
      "stui-windows-arm64/stui.bat",
      "stui-windows-arm64/stui.exe",
      "stui-windows-arm64/install.bat",
      "stui-windows-arm64/install.ps1",
    ].sort());
    const portableEntries = zipListing("stui-windows-arm64-portable.zip");
    assert.deepEqual(portableEntries, [
      "stui-windows-arm64-portable/",
      ...noticeEntries("stui-windows-arm64-portable"),
      "stui-windows-arm64-portable/codew.exe",
      "stui-windows-arm64-portable/stui.bat",
      "stui-windows-arm64-portable/stui.exe",
    ].sort());
    assert.deepEqual(zipListing("stui-windows-x64-portable.zip"), [
      "stui-windows-x64-portable/",
      ...noticeEntries("stui-windows-x64-portable"),
      "stui-windows-x64-portable/codew.exe",
      "stui-windows-x64-portable/stui.bat",
      "stui-windows-x64-portable/stui.exe",
    ].sort());

    for (const [archive, prefix, includeInstall] of [
      ["stui-windows-x64.zip", "stui-windows-x64", true],
      ["stui-windows-arm64.zip", "stui-windows-arm64", true],
      ["stui-windows-x64-portable.zip", "stui-windows-x64-portable", false],
      ["stui-windows-arm64-portable.zip", "stui-windows-arm64-portable", false],
    ]) {
      for (const file of noticeFiles) {
        assert.deepEqual(zipFile(archive, prefix + "/stui-notices/" + file), fs.readFileSync(path.join(repoRoot, file)));
      }
      const launcher = zipFile(archive, `${prefix}/stui.bat`);
      assert.deepEqual(
        launcher,
        Buffer.from(expectedLauncher, "utf8"),
        `${archive} must ship the NSIS launcher with CRLF`,
      );
      assert.match(launcher.toString("utf8"), /where wt >nul 2>nul/);
      assert.match(launcher.toString("utf8"), /stui\.exe/);
      assert.doesNotMatch(launcher.toString("utf8"), /stui-windows-x64\.exe/);
      if (includeInstall) {
        const installBat = zipFile(archive, `${prefix}/install.bat`);
        assert.deepEqual(
          installBat,
          Buffer.from(expectedInstallBat, "utf8"),
          `${archive} install.bat must be staged with CRLF`,
        );
        assert.match(installBat.toString("utf8"), /powershell\.exe -NoProfile.*install\.ps1/);
        const installPs = zipFile(archive, `${prefix}/install.ps1`);
        assert.deepEqual(installPs, Buffer.from(toCrlf(fs.readFileSync(path.join(repoRoot, "scripts/release/install.ps1"), "utf8"))));
        assert.match(installPs.toString("utf8"), /stui\.bat/);
        assert.match(installPs.toString("utf8"), /Rollback incomplete; recovery files retained/);
      }
    }

    const zipExtracted = path.join(tempRoot, "zip extracted");
    fs.mkdirSync(zipExtracted);
    execFileSync(
      "unzip",
      ["-qq", path.join(output, "stui-windows-arm64-portable.zip"), "-d", zipExtracted],
      { env: { ...process.env, TZ: "UTC" }, stdio: "pipe" },
    );
    for (const entry of ["stui.exe", "codew.exe", "stui.bat"]) {
      assert.equal(
        Math.trunc(
          fs.statSync(path.join(zipExtracted, "stui-windows-arm64-portable", entry)).mtimeMs / 1000,
        ),
        Number(sourceDateEpoch),
        `${entry} should retain the source commit timestamp`,
      );
    }
  } finally {
    fs.rmSync(tempRoot, { force: true, recursive: true });
  }
});

test("bundle helper rejects missing, malformed, and ZIP-unrepresentable release epochs", () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "stui-bundle-input-validation-"));
  const input = path.join(tempRoot, "input");
  try {
    createBundleInputs(input);

    const missingEpoch = runBundle(input, path.join(tempRoot, "missing-epoch"));
    assert.notEqual(missingEpoch.status, 0);
    assert.match(missingEpoch.stderr, /SOURCE_DATE_EPOCH is required/);

    const malformedEpoch = runBundle(input, path.join(tempRoot, "malformed-epoch"), "not-an-epoch");
    assert.notEqual(malformedEpoch.status, 0);
    assert.match(malformedEpoch.stderr, /SOURCE_DATE_EPOCH must be an integer Unix timestamp/);

    const preZipEpoch = runBundle(input, path.join(tempRoot, "pre-zip-epoch"), "0");
    assert.notEqual(preZipEpoch.status, 0);
    assert.match(preZipEpoch.stderr, /SOURCE_DATE_EPOCH must be between 315532800/);
  } finally {
    fs.rmSync(tempRoot, { force: true, recursive: true });
  }
});

test("bundle helper names a missing required release artifact", () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "stui-bundle-missing-artifact-"));
  const input = path.join(tempRoot, "input");
  try {
    createBundleInputs(input);
    fs.rmSync(path.join(input, "codew-linux-x64", "codew-linux-x64"));
    const result = runBundle(input, path.join(tempRoot, "output"), "1700000000");
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /missing required release artifact for linux-x64: .*codew-linux-x64/);
  } finally {
    fs.rmSync(tempRoot, { force: true, recursive: true });
  }
});

test("verification rejects modified and unexpected assets", async () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "stui-asset-tamper-"));
  const input = path.join(tempRoot, "input");
  const output = path.join(tempRoot, "output");
  try {
    fs.mkdirSync(input, { recursive: true });
    makeIntermediateArtifacts(input);
    await assemble(input, output);
    fs.appendFileSync(path.join(output, "stui-linux-x64"), "tampered\n");
    await assert.rejects(
      () => verifyAssetDirectory(output),
      /checksum mismatch for stui-linux-x64/,
    );

    fs.writeFileSync(path.join(output, "unexpected.txt"), "unexpected\n");
    await assert.rejects(
      () => verifyAssetDirectory(output),
      /unexpected: unexpected\.txt/,
    );
  } finally {
    fs.rmSync(tempRoot, { force: true, recursive: true });
  }
});

test("both npm packages ship the canonical release notices", () => {
  const destination = fs.mkdtempSync(path.join(os.tmpdir(), "stui-npm-notices-"));
  try {
    for (const packageName of ["stui", "runtime-sdk"]) {
      const result = execFileSync("npm", ["pack", "--offline", "--ignore-scripts", "--json", "--pack-destination", destination], {
        cwd: path.join(repoRoot, "npm", packageName), encoding: "utf8",
      });
      const archive = path.join(destination, JSON.parse(result)[0].filename);
      for (const document of ["LICENSE", "THIRD_PARTY_NOTICES.md", "docs/THIRD_PARTY_NOTICES.md"]) {
        const actual = execFileSync("tar", ["-xOzf", archive, "package/stui-notices/" + document]);
        assert.deepEqual(actual, fs.readFileSync(path.join(repoRoot, document)));
      }
    }
  } finally {
    fs.rmSync(destination, { recursive: true, force: true });
  }
});
