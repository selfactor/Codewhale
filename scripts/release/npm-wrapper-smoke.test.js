#!/usr/bin/env node

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const fsp = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const {
  CLEANUP_MAX_RETRIES,
  CLEANUP_RETRY_DELAY_MS,
  packPackage,
  parsePackJson,
  removeSmokeWorkspace,
  resolveWindowsNpmCommand,
  verifyPackedTarball,
  verifyTarballArchive,
} = require("./npm-wrapper-smoke");

test("Windows npm smoke prefers the shims installed beside Node", () => {
  const nodePath = String.raw`C:\Program Files\nodejs\node.exe`;
  for (const command of ["npm", "npx"]) {
    const shim = path.win32.join(path.win32.dirname(nodePath), `${command}.cmd`);
    assert.equal(resolveWindowsNpmCommand(command, nodePath, (file) => file === shim), shim);
    assert.equal(resolveWindowsNpmCommand(command, nodePath, () => false), command);
  }

  const installedBin = String.raw`D:\fixture\node_modules\.bin\stui.cmd`;
  assert.equal(resolveWindowsNpmCommand(installedBin, nodePath, () => true), installedBin);
});

test("npm wrapper cleanup bounds retries for transient Windows removal races", async () => {
  const calls = [];
  await removeSmokeWorkspace("C:\\Temp\\stui-smoke", async (...args) => {
    calls.push(args);
  });

  assert.deepEqual(calls, [
    [
      "C:\\Temp\\stui-smoke",
      {
        force: true,
        recursive: true,
        maxRetries: CLEANUP_MAX_RETRIES,
        retryDelay: CLEANUP_RETRY_DELAY_MS,
      },
    ],
  ]);
  assert.ok(Number.isInteger(CLEANUP_MAX_RETRIES));
  assert.ok(CLEANUP_MAX_RETRIES > 0);
  assert.ok(Number.isFinite(CLEANUP_RETRY_DELAY_MS));
  assert.ok(CLEANUP_RETRY_DELAY_MS > 0);
});

test("npm wrapper cleanup surfaces persistent removal failures", async () => {
  const failure = Object.assign(new Error("directory remains non-empty"), {
    code: "ENOTEMPTY",
  });

  await assert.rejects(
    removeSmokeWorkspace("C:\\Temp\\stui-smoke", async () => {
      throw failure;
    }),
    (error) => error === failure,
  );
});

test("parsePackJson accepts array, flat-object, and npm 12 named-object output", () => {
  assert.equal(
    parsePackJson(JSON.stringify([{ filename: "stui-0.10.6.tgz" }])),
    "stui-0.10.6.tgz",
  );
  assert.equal(
    parsePackJson(JSON.stringify({ filename: "stui-0.10.6.tgz" })),
    "stui-0.10.6.tgz",
  );
  assert.equal(
    parsePackJson(
      JSON.stringify({
        stui: {
          id: "stui@0.10.6",
          filename: "stui-0.10.6.tgz",
        },
      }),
    ),
    "stui-0.10.6.tgz",
  );
});

test("parsePackJson rejects unsafe filenames and ambiguous multi-package metadata", () => {
  for (const payload of [
    "",
    "[]",
    JSON.stringify([
      { filename: "stui-0.10.6.tgz" },
      { filename: "other-0.10.6.tgz" },
    ]),
    JSON.stringify({
      stui: { filename: "stui-0.10.6.tgz" },
      other: { filename: "other-0.10.6.tgz" },
    }),
    JSON.stringify({ stui: { filename: "../escape.tgz" } }),
    JSON.stringify({ stui: { filename: "nested/stui-0.10.6.tgz" } }),
    JSON.stringify({ stui: { filename: "nested\\stui-0.10.6.tgz" } }),
    JSON.stringify({ stui: { filename: "stui-0.10.6.zip" } }),
    JSON.stringify({ stui: { filename: " stui-0.10.6.tgz " } }),
    JSON.stringify({ stui: { filename: "" } }),
    JSON.stringify({ stui: {} }),
  ]) {
    assert.throws(() => parsePackJson(payload));
  }
});

test("verifyPackedTarball installs the exact packed tarball and runs every declared bin", async () => {
  const tempRoot = await fsp.mkdtemp(path.join(os.tmpdir(), "stui-npm-valid-fixture-"));
  try {
    const pkgDir = path.join(tempRoot, "pkg");
    const packDir = path.join(tempRoot, "pack");
    const outPath = path.join(tempRoot, "tarball.txt");
    await fsp.mkdir(path.join(pkgDir, "bin"), { recursive: true });
    await fsp.writeFile(
      path.join(pkgDir, "package.json"),
      JSON.stringify(
        {
          name: "stui-pack-fixture",
          version: "0.10.6",
          bin: {
            stui: "bin/stui.js",
            codew: "./bin/codew.js",
          },
          files: ["bin/*.js", "package.json"],
        },
        null,
        2,
      ),
      "utf8",
    );
    await fsp.writeFile(
      path.join(pkgDir, "bin", "stui.js"),
      '#!/usr/bin/env node\nif (process.argv.includes("--version")) console.log("stui 0.10.6");\n',
      { mode: 0o755 },
    );
    await fsp.writeFile(
      path.join(pkgDir, "bin", "codew.js"),
      '#!/usr/bin/env node\nif (process.argv.includes("--version")) console.log("codew 0.10.6");\n',
      { mode: 0o755 },
    );

    const stdout = execFileSync(
      process.execPath,
      [
        path.join(__dirname, "npm-wrapper-smoke.js"),
        "--pack-and-verify",
        "--package-dir",
        pkgDir,
        "--pack-dir",
        packDir,
        "--write-tarball-path",
        outPath,
      ],
      { encoding: "utf8" },
    );
    assert.match(stdout, /Verified exact npm tarball stui-pack-fixture-0\.10\.6\.tgz/);
    assert.match(stdout, /stui --version => stui 0\.10\.6/);
    assert.match(stdout, /codew --version => codew 0\.10\.6/);
    const writtenTarball = (await fsp.readFile(outPath, "utf8")).trim();
    assert.equal(writtenTarball, path.join(packDir, "stui-pack-fixture-0.10.6.tgz"));
    const stat = await fsp.stat(writtenTarball);
    assert.ok(stat.isFile());
  } finally {
    await removeSmokeWorkspace(tempRoot);
  }
});

test("verifyPackedTarball rejects a packed tarball with a missing declared launcher", async () => {
  const tempRoot = await fsp.mkdtemp(path.join(os.tmpdir(), "stui-npm-missing-bin-"));
  try {
    const pkgDir = path.join(tempRoot, "pkg");
    const packDir = path.join(tempRoot, "pack");
    await fsp.mkdir(path.join(pkgDir, "bin"), { recursive: true });
    await fsp.writeFile(
      path.join(pkgDir, "package.json"),
      JSON.stringify(
        {
          name: "stui-missing-bin-fixture",
          version: "0.10.6",
          bin: {
            stui: "bin/stui.js",
            codew: "bin/codew.js",
          },
          files: ["bin/stui.js", "package.json"],
        },
        null,
        2,
      ),
      "utf8",
    );
    await fsp.writeFile(
      path.join(pkgDir, "bin", "stui.js"),
      '#!/usr/bin/env node\nconsole.log("stui 0.10.6");\n',
      { mode: 0o755 },
    );

    const tarball = await packPackage(pkgDir, packDir);
    await assert.rejects(
      verifyPackedTarball(tarball),
      /Declared bin 'codew' target 'bin\/codew\.js' is missing from packed tarball/,
    );
  } finally {
    await removeSmokeWorkspace(tempRoot);
  }
});

test("verifyPackedTarball compares the complete native version reported by an alias", async (t) => {
  const root = await fsp.mkdtemp(path.join(os.tmpdir(), "stui-npm-version-"));
  t.after(() => removeSmokeWorkspace(root));
  const pkgDir = path.join(root, "pkg");
  await fsp.mkdir(pkgDir);
  await fsp.writeFile(
    path.join(pkgDir, "package.json"),
    JSON.stringify({
      name: "stui-version-fixture",
      version: "1.0.0",
      stuiBinaryVersion: "0.10.5",
      bin: { codew: "cli.js" },
    }),
  );
  await fsp.writeFile(
    path.join(pkgDir, "cli.js"),
    '#!/usr/bin/env node\nconsole.log("stui " + process.env.FIXTURE_NATIVE_VERSION);\n',
    { mode: 0o755 },
  );
  const tarball = await packPackage(pkgDir, path.join(root, "pack"));
  const verify = (version) =>
    verifyPackedTarball(tarball, { env: { FIXTURE_NATIVE_VERSION: version } });

  const receipt = await verify("0.10.5 (fbfb04730783)");
  assert.equal(receipt.versions.codew, "stui 0.10.5 (fbfb04730783)");
  for (const wrongVersion of ["0.10.50", "0.10.5-rc.1", "0.10.5+local"]) {
    await assert.rejects(
      verify(wrongVersion),
      /'codew --version'.*did not match expected version 0\.10\.5/,
    );
  }
});

test("verifyTarballArchive rejects a non-executable launcher on POSIX", { skip: process.platform === "win32" }, async () => {
  const tempRoot = await fsp.mkdtemp(path.join(os.tmpdir(), "stui-npm-nonexec-bin-"));
  try {
    const pkgDir = path.join(tempRoot, "pkg");
    const packDir = path.join(tempRoot, "pack");
    await fsp.mkdir(path.join(pkgDir, "bin"), { recursive: true });
    await fsp.writeFile(
      path.join(pkgDir, "package.json"),
      JSON.stringify(
        {
          name: "stui-nonexec-bin-fixture",
          version: "0.10.6",
          bin: {
            stui: "bin/stui.js",
          },
          files: ["bin/stui.js", "package.json"],
        },
        null,
        2,
      ),
      "utf8",
    );
    const binFile = path.join(pkgDir, "bin", "stui.js");
    await fsp.writeFile(binFile, '#!/usr/bin/env node\nconsole.log("0.10.6");\n', "utf8");
    await fsp.chmod(binFile, 0o644);

    const tarball = await packPackage(pkgDir, packDir);
    await assert.rejects(
      verifyTarballArchive(tarball, { requirePosixExecutable: true }),
      /Declared bin 'stui' target 'package\/bin\/stui\.js' is not executable in packed tarball/,
    );
  } finally {
    await removeSmokeWorkspace(tempRoot);
  }
});

test("verifyPackedTarball rejects wrapper version fallback when native binary is unavailable", async () => {
  const tempRoot = await fsp.mkdtemp(path.join(os.tmpdir(), "stui-npm-fallback-bin-"));
  try {
    const pkgDir = path.join(tempRoot, "pkg");
    const packDir = path.join(tempRoot, "pack");
    await fsp.mkdir(path.join(pkgDir, "bin"), { recursive: true });
    await fsp.writeFile(
      path.join(pkgDir, "package.json"),
      JSON.stringify(
        {
          name: "stui-fallback-fixture",
          version: "0.10.6",
          bin: {
            stui: "bin/stui.js",
          },
          files: ["bin/stui.js", "package.json"],
        },
        null,
        2,
      ),
      "utf8",
    );
    await fsp.writeFile(
      path.join(pkgDir, "bin", "stui.js"),
      '#!/usr/bin/env node\nconsole.log("stui (npm wrapper) v0.10.6\\nbinary: not installed (expected v0.10.6)");\n',
      { mode: 0o755 },
    );

    const tarball = await packPackage(pkgDir, packDir);
    await assert.rejects(
      verifyPackedTarball(tarball),
      /fell back to missing-binary wrapper output/,
    );
  } finally {
    await removeSmokeWorkspace(tempRoot);
  }
});

test("parsePaxPath measures PAX record lengths in UTF-8 bytes", () => {
  const { parsePaxPath } = require("./npm-wrapper-smoke");
  const makeRecord = (kv) => {
    const body = Buffer.from(` ${kv}\n`, "utf8");
    let total = body.length + 1;
    while (String(total).length + body.length !== total) {
      total = String(total).length + body.length;
    }
    return Buffer.concat([Buffer.from(String(total), "ascii"), body]);
  };
  const pax = Buffer.concat([
    makeRecord("uname=鲸鱼开发者"),
    makeRecord("path=package/bin/stui-鲸.js"),
    makeRecord("mtime=1700000000"),
  ]);
  assert.equal(parsePaxPath(pax), "package/bin/stui-鲸.js");
});

test("parsePackJson and normalizeBinMap reject shell metacharacters and leading dashes", () => {
  const { normalizeBinMap } = require("./npm-wrapper-smoke");
  for (const filename of [
    "-bad.tgz",
    "pkg&calc.tgz",
    "pkg|calc.tgz",
    "pkg name.tgz",
    "pkg%PATH%.tgz",
  ]) {
    assert.throws(() => parsePackJson(JSON.stringify({ stui: { filename } })));
  }
  for (const command of ["-bad", "cw&calc", "cw name", "cw|sh", "a..b"]) {
    assert.throws(() =>
      normalizeBinMap({
        name: "stui",
        version: "0.10.6",
        bin: { [command]: "bin/stui.js" },
      }),
    );
  }
});
