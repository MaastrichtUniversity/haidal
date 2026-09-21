# IBD Demo Input Files

The HAIDAL IBD demo processes a minimal approved synthetic IBD Excel workbook into EHRbase and OMOP.

## Included Demo File

The repository includes the approved synthetic demo input file:

```text
IBD_ETL/data/ibd_merge.xlsx
```

This file is used by the local Docker Compose demo.

## Default Paths

From the repository root:

```
IBD_ETL/data/ibd_merge.xlsx
```

From the Docker Compose setup directory:

```
../../IBD_ETL/data/ibd_merge.xlsx
```

Inside the ETL container:

```
/data/input.xlsx
```

## Configuration

The input path is configured in:

```
HAIDAL-stack/setup/.env
```

using:

```
IBD_EXCEL_HOST_PATH=../../IBD_ETL/data/ibd_merge.xlsxEXCEL_PATH=/data/input.xlsx
```

## Check the File

From the repository root:

```
ls -l IBD_ETL/data/ibd_merge.xlsx
```

From the setup directory:

```
cd HAIDAL-stack/setupls -l ../../IBD_ETL/data/ibd_merge.xlsx
```

## Override the Excel File Path

To use another approved Excel file:

```
cd HAIDAL-stack/setupIBD_EXCEL_HOST_PATH=/absolute/path/to/ibd_merge.xlsx ./up-haidal.sh
```
## Related Files

| File |  Purpose|
|--|--|
|`IBD_ETL/data/ibd_merge.xlsx`  | Minimal approved synthetic IBD Excel demo input |
|  `IBD_ETL/mapping.yaml`|  Excel-to-openEHR mapping configuration|
| `IBD_ETL/templates/opt/*.opt` | openEHR OPT templates uploaded to EHRbase |
|`IBD_ETL/ibd_etl.py`  | Python ETL script |
|`IBD_ETL/upload_templates_to_ehrbase.sh`  |  Template upload helper|
| `IBD_ETL/run_aql_checks.sh` | Optional post-ETL validation checks |


## Missing File Error

If the Excel file is missing, the startup script should fail with a clear message before running the ETL.

Expected default path:

```
../../IBD_ETL/data/ibd_merge.xlsx
```

Fix:

```
mkdir -p IBD_ETL/datacp /path/to/approved/ibd_merge.xlsx IBD_ETL/data/ibd_merge.xlsx
```

## Data Safety

The included Excel file is intended for local demo and evaluation only.

Do not replace it with real patient data unless the deployment, approval process, access control, and data protection requirements are explicitly arranged.
