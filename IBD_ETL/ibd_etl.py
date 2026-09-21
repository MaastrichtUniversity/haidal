import argparse
import os
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import requests
import yaml

import psycopg2
from psycopg2.extras import execute_values


class EhrbaseClient:
    def __init__(self, base_url: str, username: str, password: str):
        self.base_url = base_url.rstrip("/")
        self.session = requests.Session()
        self.session.auth = (username, password)
        self.session.headers.update({"Accept": "application/json"})

    def create_ehr(self, subject_id, subject_namespace, dob=None, gender=None):
        url = f"{self.base_url}/ehr"
        headers = {"Accept": "application/json", "Content-Type": "application/json"}

        payload = {
            "_type": "EHR_STATUS",
            "archetype_node_id": "openEHR-EHR-EHR_STATUS.generic.v1",
            "name": {"value": "EHR Status"},
            "subject": {
                "_type": "PARTY_SELF",
                "external_ref": {
                    "_type": "PARTY_REF",
                    "id": {
                        "_type": "GENERIC_ID",
                        "value": str(subject_id),
                        "scheme": "subjectId",
                    },
                    "namespace": str(subject_namespace),
                    "type": "PERSON",
                },
            },
            "is_queryable": True,
            "is_modifiable": True,
        }

        items = []
        if dob:
            items.append({
                "_type": "ELEMENT",
                "name": {"value": "Date of Birth"},
                "archetype_node_id": "at0002",
                "value": {"_type": "DV_DATE", "value": dob}
            })
        if gender:
            items.append({
                "_type": "ELEMENT",
                "name": {"value": "Gender"},
                "archetype_node_id": "at0003",
                "value": {"_type": "DV_TEXT", "value": gender}
            })

        if items:
            payload["other_details"] = {
                "_type": "ITEM_TREE",
                "name": {"value": "Demographics"},
                "archetype_node_id": "at0001",
                "items": items
            }
        # ---------------------------------------------

        resp = self.session.post(url, headers=headers, json=payload)

        if not resp.ok:
            print(f"  [HTTP ERROR] Failed to create EHR for subject '{subject_id}'")
            print(f"  [HTTP ERROR] status={resp.status_code}")
            resp.raise_for_status()

        # Safely extract the ehr_id
        location = resp.headers.get("Location") or resp.headers.get("location")
        if location and "/" in location:
            return location.rsplit("/", 1)[-1]
            
        etag = resp.headers.get("ETag") or resp.headers.get("etag")
        if etag:
            return etag.strip('"')

        try:
            data = resp.json()
            return (
                data.get("ehr_id", {}).get("value")
                or data.get("ehrId", {}).get("value")
                or data.get("ehrId")
            )
        except ValueError:
            print(f"  [ERROR] Could not extract ehr_id for subject {subject_id}")
            return None

    def create_composition_flat(self, ehr_id, template_id, flat_content):
        url = f"{self.base_url}/ehr/{ehr_id}/composition"
        params = {"templateId": template_id, "format": "FLAT"}
        headers = {"Content-Type": "application/json", "Accept": "application/json"}

        resp = self.session.post(url, params=params, json=flat_content, headers=headers)

        if not resp.ok:
            print(f"  [HTTP ERROR] status={resp.status_code} when creating composition")
            print(f"  [HTTP ERROR] body: {resp.text[:300]}")
            resp.raise_for_status()

        etag = (resp.headers.get("ETag") or resp.headers.get("etag") or "").strip().strip('"')
        if etag:
            return etag

        location = resp.headers.get("Location") or resp.headers.get("location") or ""
        if location and "/" in location:
            return location.rsplit("/", 1)[-1]

        try:
            data = resp.json()
            if isinstance(data, dict):
                return (
                    data.get("uid", {}).get("value")
                    or data.get("compositionUid")
                    or data.get("composition_uid")
                )
        except ValueError:
            pass
            
        return "SUCCESS_UNKNOWN_UID"


def fetch_ehr_subject_map(client: EhrbaseClient, limit: int = 100000):
    """Returns list of (ehr_id, subject_id) from EHR_STATUS."""
    q = {
        "q": f"""
        select e/ehr_id/value as ehrId,
               e/ehr_status/subject/external_ref/id/value as subjectId
        from EHR e
        limit {limit}
        """
    }
    url = f"{client.base_url}/query/aql"
    resp = client.session.post(url, json=q, headers={"Content-Type": "application/json", "Accept": "application/json"})
    resp.raise_for_status()

    data = resp.json()
    rows = data.get("rows", [])
    out = []
    for r in rows:
        ehr_id = r[0]
        subject_id = r[1]
        if ehr_id and subject_id:
            out.append((str(ehr_id), str(subject_id)))
    return out


def update_person_omop_data(pg_dsn: str, ehr_subject_pairs, subject_dobs: dict, subject_genders: dict, subject_drugs: dict):
    if not ehr_subject_pairs: return

    records = []
    for ehr_id, subject_id in ehr_subject_pairs:
        dob = subject_dobs.get(subject_id)
        gender_text = subject_genders.get(subject_id)
        gender_concept_id = 8507 if gender_text == "Male" else 8532 if gender_text == "Female" else 0
        records.append((ehr_id, subject_id, dob, gender_text, gender_concept_id))

    conn = psycopg2.connect(pg_dsn)
    try:
        with conn, conn.cursor() as cur:
            # 1. Update Person and Observation Periods
            cur.execute("drop table if exists tmp_ehr_subject;")
            cur.execute("create temp table tmp_ehr_subject (ehr_id text, subject_id text, dob date, gender_source text, gender_concept int);")
            execute_values(cur, "insert into tmp_ehr_subject values %s", records, page_size=5000)

            cur.execute("""
                update omop.person p set 
                    person_source_value = COALESCE(NULLIF(p.person_source_value, ''), t.subject_id),
                    year_of_birth = COALESCE(extract(year from t.dob), p.year_of_birth),
                    month_of_birth = COALESCE(extract(month from t.dob), p.month_of_birth),
                    day_of_birth = COALESCE(extract(day from t.dob), p.day_of_birth),
                    gender_source_value = COALESCE(t.gender_source, p.gender_source_value),
                    gender_concept_id = CASE WHEN t.gender_concept != 0 THEN t.gender_concept ELSE p.gender_concept_id END
                from omop.ehr_to_person ep join tmp_ehr_subject t on t.ehr_id = ep.ehr_id where p.person_id = ep.person_id;
            """)
            
            cur.execute("""
                insert into omop.observation_period (observation_period_id, person_id, observation_period_start_date, observation_period_end_date, period_type_concept_id)
                select p.person_id, p.person_id, COALESCE(make_date(p.year_of_birth::int, COALESCE(p.month_of_birth::int, 1), COALESCE(p.day_of_birth::int, 1)), '1900-01-01'::date), '2099-12-31'::date, 32817
                from omop.person p where not exists (select 1 from omop.observation_period op where op.person_id = p.person_id);
            """)

            cur.execute("""
                INSERT INTO omop.concept (
                    concept_id, concept_name, domain_id, vocabulary_id, concept_class_id, 
                    standard_concept, concept_code, valid_start_date, valid_end_date
                ) VALUES 
                    (1154368, 'adalimumab', 'Drug', 'RxNorm', 'Ingredient', 'S', '1154368', '1970-01-01', '2099-12-31'),
                    (6788, 'mesalamine', 'Drug', 'RxNorm', 'Ingredient', 'S', '6788', '1970-01-01', '2099-12-31'),
                    (3375821, 'infliximab', 'Drug', 'RxNorm', 'Ingredient', 'S', '3375821', '1970-01-01', '2099-12-31'),
                    (1308365, 'tofacitinib', 'Drug', 'RxNorm', 'Ingredient', 'S', '1308365', '1970-01-01', '2099-12-31'),
                    (1545995, 'vedolizumab', 'Drug', 'RxNorm', 'Ingredient', 'S', '1545995', '1970-01-01', '2099-12-31')
                ON CONFLICT (concept_id) DO NOTHING;
            """)
            # -----------------------------------------------------------------------------

            # 2. Map and Inject Drug Exposures
            if subject_drugs:
                drug_records = []
                rxnorm_map = {
                    "adalimumab": 1154368,
                    "mesalazine": 6788,
                    "infliximab": 3375821,
                    "tofacitinib": 1308365,
                    "vedolizumab": 1545995
                }
                
                for ehr_id, subject_id in ehr_subject_pairs:
                    drug_text = subject_drugs.get(subject_id)
                    if drug_text:
                        concept_id = rxnorm_map.get(str(drug_text).strip().lower(), 0)
                        drug_records.append((ehr_id, concept_id, '2023-01-01', '2023-12-31', drug_text))

                if drug_records:
                    cur.execute("drop table if exists tmp_drugs;")
                    cur.execute("create temp table tmp_drugs (ehr_id text, concept_id int, start_date date, end_date date, drug_source text);")
                    execute_values(cur, "insert into tmp_drugs values %s", drug_records, page_size=5000)
                    
                    cur.execute("""
                        insert into omop.drug_exposure (
                            drug_exposure_id, person_id, drug_concept_id, drug_exposure_start_date, drug_exposure_start_datetime,
                            drug_exposure_end_date, drug_exposure_end_datetime, drug_type_concept_id, drug_source_value
                        )
                        select
                            COALESCE((select max(drug_exposure_id) from omop.drug_exposure), 0) + row_number() over(),
                            ep.person_id, t.concept_id, t.start_date, t.start_date::timestamp, t.end_date, t.end_date::timestamp, 32817, t.drug_source
                        from tmp_drugs t join omop.ehr_to_person ep on ep.ehr_id = t.ehr_id;
                    """)
                    print(f"[OK] Generated {cur.rowcount} exact RxNorm DRUG_EXPOSURE records for ATLAS.")
            conn.commit()
    finally:
        conn.close()
# ----------------- Normalizers -----------------


def normalize_smoking_status(value):
    if pd.isna(value): 
        return None
    v = str(value).lower()
    
    # openEHR local codes for tobacco smoking summary
    if "vroeger" in v or "former" in v: 
        return ("Former smoker", "at0005", "local")
    if "nooit" in v or "niet-roker" in v or "passief" in v: 
        return ("Never smoked", "at0006", "local")
    if "dagelijks" in v or "current" in v or "roker" in v: 
        return ("Current smoker", "at0003", "local")
    
    return None

def normalize_datetime(value):
    if value is None or (isinstance(value, float) and pd.isna(value)):
        return None
    if isinstance(value, pd.Timestamp):
        return value.to_pydatetime().replace(microsecond=0).isoformat()
    s = str(value).strip()
    if not s:
        return None
    if s.isdigit() and 30000 <= int(s) <= 50000:
        dt = pd.to_datetime('1899-12-30') + pd.to_timedelta(int(s), unit='D')
        return dt.to_pydatetime().replace(microsecond=0).isoformat()    
    if len(s) >= 10 and s[4] == "-" and s[7] == "-":
        dt = pd.to_datetime(s, errors="coerce", dayfirst=False)
    else:
        dt = pd.to_datetime(s, errors="coerce", dayfirst=True)
    if pd.isna(dt):
        return None
    py = dt.to_pydatetime().replace(microsecond=0)
    return py.isoformat()

def normalize_dob(value: str):
    """Normalize DOB to ISO date format YYYY-MM-DD"""
    dt = pd.to_datetime(value, errors="coerce")
    if pd.isna(dt):
        return None
    return dt.date().isoformat()

def _put_value(flat: dict, target_path: str, value: str):
    base = target_path.split("|", 1)[0]
    plain_text_leaf_suffixes = ("/product_code", "/administrative_gender")
    if (base.startswith("ctx/") or "/context/" in base or base.endswith(plain_text_leaf_suffixes)):
        flat[base] = value
    else:
        flat[f"{base}|value"] = value

def _put_quantity(flat: dict, target_path: str, magnitude: float, unit: str):
    base = target_path.split("|", 1)[0]
    flat[f"{base}|magnitude"] = magnitude
    flat[f"{base}|unit"] = unit

def normalize_height_to_cm(raw):
    if raw is None or (isinstance(raw, float) and pd.isna(raw)) or pd.isna(raw):
        return None
    s = str(raw).strip().lower().replace(",", ".")
    import re
    m = re.search(r"(\d+(\.\d+)?)", s)
    if not m:
        return None
    x = float(m.group(1))
    if 0 < x < 3:
        x = x * 100.0
    return (round(x, 2), "cm")

def normalize_admin_gender(value: str):
    
    if value is None or (isinstance(value, float) and pd.isna(value)):
        return None
    v = str(value).strip().lower()
    if v in ("m", "male", "man", "mannelijk", "1"):
        return ("Male", "M", "AdministrativeGender")
    if v in ("f", "female", "vrouw", "vrouwelijk", "v", "2"):
        return ("Female", "F", "AdministrativeGender")
    if v == "male": return ("Male", "M", "AdministrativeGender")
    if v == "female": return ("Female", "F", "AdministrativeGender")
    return None

def normalize_ibd_type(value: str):
    if not value or pd.isna(value):
        return None
    v = str(value).strip().lower()
    if "crohn" in v: return ("Ziekte van Crohn", "34000006", "SNOMED CT")
    elif "ulcerative" in v or "colitis" in v: return ("Colitis ulcerosa", "64766004", "SNOMED CT")
    elif "undetermined" in v or "ibd-u" in v: return ("IBD-Undetermined", "x", "SNOMED CT")
    return None

def normalize_priq_ordinal(value: str):
    if not value or pd.isna(value):
        return None
    v = str(value).strip().lower()
    mapping = {
        "no infection": (0, "at0.1", "No infection"),
        "mild": (1, "at0.2", "Mild"),
        "moderate": (2, "at0.3", "Moderate"),
        "severe": (3, "at0.4", "Severe"),
    }
    return mapping.get(v)

def normalize_bool(value):
    if value is None or (isinstance(value, float) and pd.isna(value)): return None
    v = str(value).strip().lower()
    if v in ("1", "true", "yes", "ja", "y"): return True
    if v in ("0", "false", "no", "nee", "n"): return False
    return None

def _put_coded_text(flat: dict, target_path: str, value: str, code: str, terminology: str):
    base = target_path.split("|", 1)[0] 
    flat[f"{base}|value"] = value
    flat[f"{base}|code"] = code
    flat[f"{base}|terminology"] = terminology    


def build_flat_from_row(row, mappings: dict, template_id: str = None) -> dict:
    flat = {}

    def to_str(v):
        if v is None or (isinstance(v, float) and pd.isna(v)) or pd.isna(v):
            return None
        if isinstance(v, pd.Timestamp):
            return v.isoformat()
        s = str(v).strip()
        return s if s else None

    for excel_col, flat_path in mappings.items():
        if excel_col not in row.index:
            continue

        raw = row[excel_col]
        s = to_str(raw)
        if not s:
            continue

        base_path = flat_path.split("|", 1)[0]
        clean_col = excel_col.strip()

        if clean_col in ("Geboortedatum", "Date of Birth (Age of Diagnosis) -Geboortedatum"):
            continue # Handled in main() for OMOP fix

        if clean_col in ("Geslacht", "Gender-Geslacht"):
            norm = normalize_admin_gender(s)
            print(f"Normalized gender for '{s}' → {norm}")
            if norm:
                val, code, term = norm
                if template_id == "generic_static_omop":
                    _put_value(flat, base_path, val) # DV_TEXT
                else:
                    _put_coded_text(flat, base_path, value=val, code=code, terminology=term) # DV_CODED_TEXT
            continue

        if clean_col in ("Length(BMI)-Lengte", "Lengte", "Height (m)"):
            h = normalize_height_to_cm(raw)
            if h:
                mag, unit = h
                _put_quantity(flat, base_path, magnitude=mag, unit=unit)
            continue

        if clean_col in ("Date of diagnosis (Age of diagnosis)", "Datum diagnose", "Date of diagnosis"):
            dt = normalize_datetime(raw)
            if dt:
                flat[base_path] = dt
                if template_id == "generic_static":
                    flat.setdefault("generic_static/diagnose_datum/problem_diagnosis_name|value", "Diagnosis recorded")
                elif template_id == "generic_static_omop":
                    flat.setdefault("generic_static_omop/date_of_diagnosis/problem_diagnosis_name|value", "Diagnosis recorded")
            continue

        if "Heeft u een medische voorgeschiedenis" in clean_col:
            b = normalize_bool(raw)
            if b is not None: flat[base_path] = b
            continue

        if "Type IBD" in clean_col or "IBD type" in clean_col or "IBD-type bij bezoek" in clean_col:
            norm = normalize_ibd_type(s)
            if norm:
                val, code, term = norm
                _put_coded_text(flat, base_path, value=val, code=code, terminology=term)
            continue
        
        if clean_col == "weight":
            try:
                _put_quantity(flat, base_path, magnitude=float(raw), unit="kg")
            except (ValueError, TypeError): pass
            continue
        
        if clean_col == "BMI":
            try:
                _put_quantity(flat, base_path, magnitude=float(raw), unit="kg/m2")
            except (ValueError, TypeError): pass
            continue
        
        if "Smoking" in clean_col:
            norm = normalize_smoking_status(raw)
            if norm:
                val, code, term = norm

                flat[f"{base_path}|code"] = code
                flat[f"{base_path}|value"] = val
            continue

        if "C-Reactive Protein" in clean_col:
            try:
                _put_quantity(flat, base_path, magnitude=float(raw), unit="mg/L")
                flat["ibd_generic_clinical_omop/lab_1_crp/laboratory_test_result/any_event:0/test_name|value"] = "C-Reactive Protein"
                flat["ibd_generic_clinical_omop/lab_1_crp/laboratory_test_result/any_event:0/laboratory_analyte_result/analyte_name|value"] = "C-Reactive Protein"
            except (ValueError, TypeError): pass
            continue

        if "Fecal calprotectin" in clean_col:
            try:
                _put_quantity(flat, base_path, magnitude=float(raw), unit="ug/g")
                flat["ibd_generic_clinical_omop/lab_2_calprotectin/laboratory_test_result/any_event:0/test_name|value"] = "Fecal calprotectin"
                flat["ibd_generic_clinical_omop/lab_2_calprotectin/laboratory_test_result/any_event:0/laboratory_analyte_result/analyte_name|value"] = "Fecal calprotectin"
            except (ValueError, TypeError): pass
            continue

# ---------------- Medication / hospitalization / assessment / encounter dates ----------------
        if (
            "start_date" in clean_col 
            or "end_date" in clean_col 
            or "hospitalization dates" in clean_col.lower() 
            or clean_col == "IBDcontrol questions"
            or "Datum tijd" in clean_col
            or "Date of diagnose" in clean_col 
        ):
            dt = normalize_datetime(raw)
            if dt: 
                if "context/start_time" in base_path:
                    flat[base_path] = dt
                else:
                    flat[base_path] = dt 
            continue

        if "MIAH" in clean_col:
            try:
                flat[f"{base_path}|magnitude"] = float(raw)
                flat[f"{base_path}|unit"] = "score"
            except (ValueError, TypeError): pass
            continue

        if "PRIQ" in clean_col:
                    norm = normalize_priq_ordinal(s)
                    if norm:
                        ordinal, code, text = norm
                        flat[f"{base_path}|code"] = code
                        flat[f"{base_path}|terminology"] = "local"
                    continue

        import re
        if re.match(r"^Q\d+$", clean_col) or "IBD-Control Q" in clean_col:
            b = normalize_bool(raw)
            if b is not None: flat[base_path] = b
            continue

        if "Total score" in clean_col:
            try: flat[base_path] = int(float(raw))
            except (ValueError, TypeError): pass
            continue

        _put_value(flat, base_path, s)

    # Defaults
    flat.setdefault("ctx/language", "en")
    flat.setdefault("ctx/territory", "NL")
    flat.setdefault("ctx/composer_name", "IBD-ETL")

    if "ctx/time" not in flat:
            if "Datum tijd" in row.index and not pd.isna(row["Datum tijd"]):
                v = row["Datum tijd"]
                norm_dt = normalize_datetime(v)
                if norm_dt:
                    flat["ctx/time"] = norm_dt
                else:
                    flat["ctx/time"] = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
            else:
                flat["ctx/time"] = datetime.now(timezone.utc).replace(microsecond=0).isoformat()

    return flat

def patch_followup_visit_payload(flat: dict) -> dict:
    out = dict(flat)
    out.setdefault("ibd-specific_follow-up_visit/wat_is_het_type_poli-bezoek/wat_is_het_type_poli-bezoek", "routine")
    return out

def patch_intake_visit_omop(flat: dict) -> dict:
    out = dict(flat)
    prefix = "ibd_specific_intake_visit_omop"
    
    # 1. Boilerplate Context & Composition details
    out.setdefault(f"{prefix}/category|code", "433")
    out.setdefault(f"{prefix}/category|value", "event")
    out.setdefault(f"{prefix}/category|terminology", "openehr")
    out.setdefault(f"{prefix}/context/setting|code", "238")
    out.setdefault(f"{prefix}/context/setting|value", "other care")
    out.setdefault(f"{prefix}/context/setting|terminology", "openehr")
    out.setdefault(f"{prefix}/language|code", "en")
    out.setdefault(f"{prefix}/language|terminology", "ISO_639-1")
    out.setdefault(f"{prefix}/territory|code", "NL")
    out.setdefault(f"{prefix}/territory|terminology", "ISO_3166-1")
    out.setdefault(f"{prefix}/composer|name", "IBD-ETL")
    
    visit_time = out.get("ctx/time", "2023-01-01T10:00:00Z")
    out.setdefault(f"{prefix}/context/start_time", visit_time)

    # 2. Inject Mandatory Lab Test & Symptom Names (Added any_event:0 and |value)
    out.setdefault(f"{prefix}/scores_and_clinical_activity/miah_score/any_event:0/test_name|value", "MIAH")
    out.setdefault(f"{prefix}/scores_and_clinical_activity/total_score/any_event:0/test_name|value", "Total Score")
    out.setdefault(f"{prefix}/questionnaires_and_outcomes/priq_outcomes/any_event:0/test_name|value", "PRIQ Outcomes")

    # Inject the symptom name for Q1-Q8, only if that specific question was mapped
    for i in range(8):
        q_path = f"{prefix}/questionnaires_and_outcomes/ibd_control_questionnaire/any_event:0/specific_symptom_sign:{i}"
        if f"{q_path}/presence" in out:
            out.setdefault(f"{q_path}/symptom_sign_name|value", f"Q{i+1}")

    # 3. Map Dutch clinical terms to standard English terms
    diag_path = f"{prefix}/diagnosis_prior_therapies/ibd_diagnosis/problem_diagnosis_name"
    if diag_path in out:
        mapping = {
            "Ziekte van Crohn": "Crohn's disease",
            "Colitis ulcerosa": "Ulcerative colitis",
            "IBD-Undetermined": "Inflammatory bowel disease - unclassified"
        }
        out[diag_path] = mapping.get(out[diag_path], out[diag_path])
        
    return out


def _get_environment_value(*names):
    """Return the first defined, non-empty environment value."""
    for name in names:
        value = os.environ.get(name)
        if value is not None:
            if not value.strip():
                raise ValueError(f"{name} must not be empty")
            return value

    return None


def _normalize_ehrbase_api_url(base_url: str) -> str:
    """Accept either the EHRbase context URL or the complete REST API URL."""
    normalized_url = base_url.rstrip("/")
    api_suffix = "/rest/openehr/v1"

    if normalized_url.endswith(api_suffix):
        return normalized_url

    return f"{normalized_url}{api_suffix}"


def apply_environment_overrides(cfg: dict) -> dict:
    """
    Apply deployment-specific environment values over mapping.yaml defaults.

    Precedence:
        environment variable -> mapping.yaml value
    """
    ehrbase_cfg = cfg.setdefault("ehrbase", {})
    ehrbase_auth_cfg = ehrbase_cfg.setdefault("auth", {})
    omop_cfg = cfg.setdefault("omop", {})

    ehrbase_api_url = _get_environment_value(
        "EHRBASE_API_BASE_URL",
        "EHRBASE_BASE_URL",
    )
    if ehrbase_api_url is not None:
        ehrbase_cfg["base_url"] = _normalize_ehrbase_api_url(
            ehrbase_api_url
        )

    ehrbase_username = _get_environment_value(
        "EHRBASE_USER",
        "EHRBASE_BASIC_USER",
    )
    if ehrbase_username is not None:
        ehrbase_auth_cfg["username"] = ehrbase_username

    ehrbase_password = _get_environment_value(
        "EHRBASE_PASSWORD",
        "EHRBASE_BASIC_PASS",
    )
    if ehrbase_password is not None:
        ehrbase_auth_cfg["password"] = ehrbase_password

    subject_namespace = _get_environment_value(
        "EHRBASE_SUBJECT_NAMESPACE"
    )
    if subject_namespace is not None:
        ehrbase_cfg["subject_namespace"] = subject_namespace

    omop_environment_mapping = {
        "OMOP_DB_HOST": "host",
        "CDM_DB_NAME": "dbname",
        "CDM_DB_USER": "user",
        "CDM_DB_PASSWORD": "password",
        "CDM_SCHEMA": "schema",
    }

    for environment_name, config_name in omop_environment_mapping.items():
        value = _get_environment_value(environment_name)
        if value is not None:
            omop_cfg[config_name] = value

    omop_port = _get_environment_value("OMOP_DB_PORT")
    if omop_port is not None:
        try:
            parsed_port = int(omop_port)
        except ValueError as exc:
            raise ValueError(
                "OMOP_DB_PORT must be an integer"
            ) from exc

        if not 1 <= parsed_port <= 65535:
            raise ValueError(
                "OMOP_DB_PORT must be between 1 and 65535"
            )

        omop_cfg["port"] = parsed_port

    return cfg


def load_config(path: Path) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        cfg = yaml.safe_load(f) or {}

    if not isinstance(cfg, dict):
        raise ValueError(
            f"Configuration file must contain a YAML mapping: {path}"
        )

    return apply_environment_overrides(cfg)

def get_run_mode() -> str:
    """Return and validate the requested ETL execution mode."""
    run_mode = os.environ.get("RUN_MODE", "ehr").strip().lower()

    supported_modes = {"ehr", "omop"}
    if run_mode not in supported_modes:
        supported = ", ".join(sorted(supported_modes))
        raise ValueError(
            f"RUN_MODE must be one of: {supported}. "
            f"Received: {run_mode!r}"
        )

    return run_mode

def process_row(
    row,
    subject_id,
    subject_ehr,
    subject_namespace,
    template_id,
    mappings,
    client,
    dry_run,
    dob=None,
    gender=None,
):
    if pd.isna(subject_id):
        return False

    subject_id = str(subject_id).strip()
    if not subject_id:
        return False

    flat_content = build_flat_from_row(
        row,
        mappings,
        template_id=template_id,
    )

    # Apply template-specific payload corrections.
    if template_id == "ibd_specific_follow-up_visit":
        flat_content = patch_followup_visit_payload(flat_content)
    elif template_id == "ibd_generic_clinical_omop":
        flat_content = patch_generic_clinical_omop(flat_content)
    elif template_id == "ibd_follow_up_omop":
        flat_content = patch_follow_up_omop(flat_content)
    elif template_id == "ibd_specific_intake_visit_omop":
        flat_content = patch_intake_visit_omop(flat_content)

    if not flat_content:
        return False

    # Dry-run must finish before any EHRbase client method is called.
    if dry_run:
        print(
            "[DRY RUN] Would create composition "
            f"for subject={subject_id!r}, template={template_id!r}"
        )
        return True

    try:
        ehr_id = subject_ehr.get(subject_id)

        if not ehr_id:
            ehr_id = client.create_ehr(
                subject_id,
                subject_namespace,
                dob=dob,
                gender=gender,
            )
            subject_ehr[subject_id] = ehr_id

        comp_uid = client.create_composition_flat(
            ehr_id,
            template_id,
            flat_content,
        )
        return bool(comp_uid)
    except requests.HTTPError as exc:
        print(
            "[ERROR] EHRbase request failed "
            f"for subject={subject_id!r}, template={template_id!r}: {exc}"
        )
        return False

def patch_generic_clinical_omop(flat: dict) -> dict:
    out = dict(flat)
    out.setdefault("ibd_generic_clinical_omop/category|code", "433")
    out.setdefault("ibd_generic_clinical_omop/category|value", "event")
    out.setdefault("ibd_generic_clinical_omop/category|terminology", "openehr")
    
    visit_time = out.get("ctx/time")
    out.setdefault("ibd_generic_clinical_omop/context/start_time", visit_time)
    

    if "ibd_generic_clinical_omop/medications/medication_summary/medication_name|value" in out:
        out.setdefault("ibd_generic_clinical_omop/medications/medication_summary/onset_of_use", visit_time)


    out.setdefault("ibd_generic_clinical_omop/context/setting|code", "238")
    out.setdefault("ibd_generic_clinical_omop/context/setting|value", "other care")
    out.setdefault("ibd_generic_clinical_omop/context/setting|terminology", "openehr")
    out.setdefault("ibd_generic_clinical_omop/language|code", "en")
    out.setdefault("ibd_generic_clinical_omop/language|terminology", "ISO_639-1")
    out.setdefault("ibd_generic_clinical_omop/territory|code", "NL")
    out.setdefault("ibd_generic_clinical_omop/territory|terminology", "ISO_3166-1")
    out.setdefault("ibd_generic_clinical_omop/composer|name", "IBD-ETL")
    return out


def patch_follow_up_omop(flat: dict) -> dict:
    out = dict(flat)
    
    # Category and Setting
    out.setdefault("ibd_follow_up_omop/category|code", "433")
    out.setdefault("ibd_follow_up_omop/category|value", "event")
    out.setdefault("ibd_follow_up_omop/category|terminology", "openehr")

    out.setdefault("ibd_follow_up_omop/context/setting|code", "238")
    out.setdefault("ibd_follow_up_omop/context/setting|value", "other care")
    out.setdefault("ibd_follow_up_omop/context/setting|terminology", "openehr")

    # Language and Territory 
    out.setdefault("ibd_follow_up_omop/language|code", "en")
    out.setdefault("ibd_follow_up_omop/language|terminology", "ISO_639-1")
    
    out.setdefault("ibd_follow_up_omop/territory|code", "NL")

    out.setdefault("ibd_follow_up_omop/territory|terminology", "ISO_3166-1")

    out.setdefault("ibd_follow_up_omop/composer|name", "IBD-ETL")
    out.setdefault("ibd_follow_up_omop/context/start_time", datetime.now(timezone.utc).isoformat())

    # Map the Dutch terms
    diag_path = "ibd_follow_up_omop/ibd_type/problem_diagnosis/problem_diagnosis_name"
    if diag_path in out:
        mapping = {
            "Ziekte van Crohn": "Crohn's disease",
            "Colitis ulcerosa": "Ulcerative colitis",
            "IBD-Undetermined": "Inflammatory bowel disease - unclassified"
        }
        out[diag_path] = mapping.get(out[diag_path], out[diag_path])
        
    return out

def main():
    parser = argparse.ArgumentParser(
        description="HAIDAL IBD Excel → EHRbase/OMOP ETL"
    )
    parser.add_argument(
        "--excel",
        required=True,
        help="Path to the approved IBD Excel file",
    )
    parser.add_argument(
        "--config",
        required=True,
        help="Path to the mapping configuration YAML",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate input and build payloads without writing to EHRbase or OMOP",
    )
    args = parser.parse_args()

    try:
        run_mode = get_run_mode()
    except ValueError as exc:
        parser.error(str(exc))

    excel_path = Path(args.excel)
    config_path = Path(args.config)

    if not excel_path.is_file():
        parser.error(f"Excel input file not found: {excel_path}")

    if not config_path.is_file():
        parser.error(f"Mapping configuration not found: {config_path}")

    cfg = load_config(config_path)
    sheets_cfg = cfg["sheets"]

    client = EhrbaseClient(
        base_url=cfg["ehrbase"]["base_url"],
        username=cfg["ehrbase"]["auth"]["username"],
        password=cfg["ehrbase"]["auth"]["password"],
    )
    subject_namespace = cfg["ehrbase"].get(
        "subject_namespace",
        "IBD-COHORT",
    )

    subject_ehr = {}
    subject_dobs = {}
    subject_genders = {}
    subject_drugs = {}

    for sheet_cfg in sheets_cfg:
        sheet_name = sheet_cfg["sheet_name"]
        template_id = sheet_cfg["template_id"]
        subject_id_column = sheet_cfg["subject_id_column"]
        mappings = sheet_cfg.get("mappings", {})
        unique_per_subject = sheet_cfg.get(
            "unique_per_subject",
            False,
        )

        df = pd.read_excel(
            excel_path,
            sheet_name=sheet_name,
        )
        df.columns = [str(column).strip() for column in df.columns]

        if subject_id_column not in df.columns:
            raise ValueError(
                f"Subject ID column {subject_id_column!r} "
                f"was not found in sheet {sheet_name!r}"
            )

        if unique_per_subject:
            iterator = (
                df.groupby(subject_id_column)
                .first()
                .reset_index()
                .iterrows()
            )
        else:
            iterator = df.iterrows()

        processed_count = 0

        for _, row in iterator:
            raw_subject_id = row[subject_id_column]

            if pd.isna(raw_subject_id):
                print(
                    f"[SKIP] Missing subject identifier "
                    f"in sheet {sheet_name!r}"
                )
                continue

            subject_id = str(raw_subject_id).strip()
            if not subject_id:
                print(
                    f"[SKIP] Empty subject identifier "
                    f"in sheet {sheet_name!r}"
                )
                continue

            # Capture values used by the direct OMOP synchronization path.
            if "Drug" in row and pd.notna(row["Drug"]):
                subject_drugs[subject_id] = str(row["Drug"]).strip()

            dob_column = (
                "Date of Birth (Age of Diagnosis) -Geboortedatum"
            )
            if dob_column in row:
                dob = normalize_dob(row[dob_column])
                if dob:
                    subject_dobs[subject_id] = dob

            if "Gender-Geslacht" in row:
                gender = normalize_admin_gender(row["Gender-Geslacht"])
                if gender:
                    subject_genders[subject_id] = gender[0]

            if run_mode == "ehr":
                processed = process_row(
                    row=row,
                    subject_id=subject_id,
                    subject_ehr=subject_ehr,
                    subject_namespace=subject_namespace,
                    template_id=template_id,
                    mappings=mappings,
                    client=client,
                    dry_run=args.dry_run,
                    dob=subject_dobs.get(subject_id),
                    gender=subject_genders.get(subject_id),
                )

                if processed:
                    processed_count += 1
            else:
                # OMOP mode collects source values before synchronization.
                processed_count += 1

        if run_mode == "ehr" and args.dry_run:
            print(
                f"Validated {processed_count} composition payloads "
                f"from sheet {sheet_name!r}"
            )
        elif run_mode == "ehr":
            print(
                f"Created {processed_count} compositions "
                f"from sheet {sheet_name!r}"
            )
        else:
            print(
                f"Processed {processed_count} rows "
                f"from sheet {sheet_name!r} for OMOP synchronization"
            )

    if run_mode != "omop":
        return

    omop_cfg = cfg["omop"]
    omop_schema = str(
        omop_cfg.get("schema", "omop")
    ).strip()

    # The current demographic workaround contains SQL explicitly targeting
    # omop.* tables. Reject another value instead of pretending it is applied.
    if omop_schema != "omop":
        parser.error(
            "The current direct OMOP synchronization supports only "
            "CDM_SCHEMA=omop because its SQL targets the omop schema."
        )

    if args.dry_run:
        print(
            "[DRY RUN] OMOP source values were parsed successfully. "
            "No EHRbase or OMOP writes were performed."
        )
        return

    pg_dsn = _get_environment_value("OMOP_POSTGRES_DSN")

    if pg_dsn is None:
        pg_dsn = (
            f"host={omop_cfg['host']} "
            f"port={omop_cfg['port']} "
            f"dbname={omop_cfg['dbname']} "
            f"user={omop_cfg['user']} "
            f"password={omop_cfg['password']}"
        )

    print(
        "\n=== Synchronizing demographics and drug data "
        "to OMOP ==="
    )
    update_person_omop_data(
        pg_dsn,
        fetch_ehr_subject_map(client),
        subject_dobs,
        subject_genders,
        subject_drugs,
    )


if __name__ == "__main__":
    main()
