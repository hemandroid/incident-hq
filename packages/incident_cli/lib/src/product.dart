/// The one place the product name lives; the rename tool edits this file.
const productName = 'incident';

String get productDisplayName =>
    productName[0].toUpperCase() + productName.substring(1);

/// Mirror `public_repo` and `engine_version` in product.yaml (a test checks):
/// where the compiled engine is released, and which release to use.
const publicRepo = 'hemandroid/incident-hq';
const engineVersion = '1.0.0';
