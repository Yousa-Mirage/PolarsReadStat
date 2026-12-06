export LANG := "en_US.UTF-8"
export LC_ALL := "en_US.UTF-8"

alias fmt := format
alias doc := build
alias lint := check
alias icon := logo

# List all available commands
default:
    @just --list

# Format all R and Rust source files
format:
    @air format .
    @cargo fmt --manifest-path src/rust/Cargo.toml
    @echo "✅ All files formatted!"

# Check all source files with jarl and clippy
check:
    @jarl check .
    @Rscript -e "devtools::spell_check()"
    @cargo clippy --manifest-path src/rust/Cargo.toml --workspace --all-targets -- -D warnings
    @echo "✅ All checks passed!"

# Clean up build artifacts
clean:
    cargo clean --manifest-path src/rust/Cargo.toml
    @echo "✅ Cleaned up!"

# Update the bindings and build the package
build:
    @savvy-cli update .
    @Rscript -e "devtools::document()"
    @echo "✅ Package built successfully!"

# Run all tests for R and Rust
test:
    TESTTHAT_CPUS=4 Rscript -e "devtools::test(reporter = 'summary')"
    cargo test --quiet --manifest-path src/rust/Cargo.toml --workspace

# Download the test fixtures from upstream
fixtures:
    @Rscript tools/download-fixtures.R

# Build the package tarball
pkg-build:
    Rscript -e "devtools::build(path = '.')"
    @echo "✅ Package built successfully!"

# Run R CMD check on the package
pkg-check:
    Rscript -e 'devtools::check(document = FALSE, remote = TRUE, error_on = "warning")'

# Render the documentations and build the site
site:
    @Rscript tools/build-site.R
    @open docs/index.html || true
    @echo "✅ Site built successfully!"

# Update the wordlist for spell checking
update-wordlist:
    Rscript -e "spelling::update_wordlist(confirm = FALSE)"
    @echo "✅ Wordlist updated successfully!"

logo:
    @Rscript tools/build-logo.R
    @echo "✅ Icon generated successfully!"
