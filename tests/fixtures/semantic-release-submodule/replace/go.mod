# Fixture fuer failure-paths-nightly.yml: ein replace im go.mod muss rot machen
module example.com/fixture/tests/fixtures/semantic-release-submodule/replace

go 1.22

replace example.com/fixture/ok => ../ok
