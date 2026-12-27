// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async fn main {
  @cli.run(derive_generator(), @env.args()[1:])
}
