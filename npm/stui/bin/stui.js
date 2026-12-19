#!/usr/bin/env node

const { runStui, reportStartFailure } = require("../scripts/run");

runStui().catch((error) => {
  reportStartFailure("stui", error);
  process.exit(1);
});
