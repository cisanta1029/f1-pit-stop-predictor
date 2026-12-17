# F1 Pit Stop Predictor. Details to follow.

![CI](https://github.com/cisanta1029/f1-pit-stop-predictor/actions/workflows/ci.yml/badge.svg)

# end to end project in python - data ingestion, database, and machine learning.

## project structure

```
.github/workflows/ci.yml              # Github Actions CI pipeline
f1pit/                                # Python package
│
├── __init__.py
├── dbt_models/
│   ├── f1pit/
│   │   ├── models/           # dbt models (inferred from dbt_project.yml)
│   │   └── schemas.yml       # dbt schema definitions
│   ├── profiles.yml          # dbt profiles for local/CI runs (DuckDB)
│   └── dbt_project.yml       # dbt project definition + model discovery
├── main.py                   # Top-level CLI/script entry point
│
├── tests/
│   ├── __init__.py
│   ├── test_smoke.py         # Package-level smoke test
│   └── dbt/
│       ├── fixtures/         # Example F1 test data files
│       └── test_dbt.py       # Integration tests for dbt models + lineage
│
├── .gitignore
├── .ruff.toml                  # Ruff linter configuration
├── pyproject.toml              # Python packaging (src layout) + uv metadata
├── README.md
```