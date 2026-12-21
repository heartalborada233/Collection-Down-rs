fn main() {
    println!("cargo:rerun-if-changed=../pubspec.yaml");
    let spec = std::fs::read_to_string("../pubspec.yaml").expect("app/pubspec.yaml");
    let version = spec
        .lines()
        .find_map(|line| line.strip_prefix("version:"))
        .and_then(|line| line.split_whitespace().next())
        .and_then(|version| version.split('+').next())
        .expect("missing app version");
    println!("cargo:rustc-env=COLLECTION_APP_VERSION={version}");
}
