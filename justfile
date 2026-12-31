export LANG := "en_US.UTF-8"
export LC_ALL := "en_US.UTF-8"

alias fmt := format
alias doc := build
alias lint := check
alias icon := logo

# List all available commands
default:
    @just --list

# Format all R source files
format:
    @air format .
    @echo "✅ All files formatted!"

# Check all source files with jarl
check:
    @jarl check .
    @Rscript -e "devtools::spell_check()"
    @echo "✅ All checks passed!"

# Update NAMESPACE and the help pages
build:
    @Rscript -e "devtools::document()"
    @echo "✅ Package built successfully!"

# Run all tests
test:
    TESTTHAT_CPUS=4 Rscript -e "devtools::test(reporter = 'summary')"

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
