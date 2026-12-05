# Fixture fuer failure-paths-nightly.yml: ein replace im go.mod muss rot machen
module example.com/fixture/replace

go 1.22

replace example.com/fixture/ok => ../ok
