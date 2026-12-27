// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Construct the `ModelGenerator` used by the `cmd/derive` executable.
fn derive_generator() -> @codegen.ModelGenerator {
  @codegen.ModelGenerator::new()
}
