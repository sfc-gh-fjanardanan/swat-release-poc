CREATE TABLE IF NOT EXISTS FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}.CONFIG (KEY VARCHAR, VALUE VARCHAR);

CREATE TABLE IF NOT EXISTS FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}.RUN_LOG (
  RUN_ID VARCHAR, CODE_REF VARCHAR, COMMIT_SHA VARCHAR, STARTED_AT TIMESTAMP_LTZ, STATUS VARCHAR);

CREATE TABLE IF NOT EXISTS FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}.DEPLOY_LOG (
  CODE_REF VARCHAR, DEPLOYED_BY VARCHAR, DEPLOYED_AT TIMESTAMP_LTZ);

CREATE OR REPLACE PROCEDURE FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}.START_RUN()
RETURNS VARCHAR
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python')
HANDLER = 'main'
EXECUTE AS CALLER
AS
$$
import uuid

REPO = "FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC.SWAT_REPO"
SCHEMA = "FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}"

def main(session):
    session.sql(f"ALTER GIT REPOSITORY {REPO} FETCH").collect()
    ref = session.sql(f"SELECT VALUE FROM {SCHEMA}.CONFIG WHERE KEY = 'code_ref'").collect()[0][0]
    kind = "TAGS" if ref.startswith("v") else "BRANCHES"
    rows = session.sql(f"SHOW GIT {kind} IN GIT REPOSITORY {REPO}").collect()
    sha = [r["commit_hash"] for r in rows if r["name"] == ref][0]
    run_id = str(uuid.uuid4())
    session.sql(
        f"INSERT INTO {SCHEMA}.RUN_LOG SELECT ?, ?, ?, CURRENT_TIMESTAMP(), 'STARTED'",
        params=[run_id, ref, sha],
    ).collect()
    return run_id
$$;

CREATE OR REPLACE PROCEDURE FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}.RUN_STEP(STEP VARCHAR, RUN_ID VARCHAR)
RETURNS VARCHAR
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-connector-python')
HANDLER = 'main'
EXECUTE AS CALLER
AS
$$
import io
import re
from snowflake.connector.util_text import split_statements

REPO = "@FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC.SWAT_REPO"
SCHEMA = "FJ_LACARE_SWAT_MOCK.SWAT_RELEASE_POC_{{ env }}"
TOKENS = {
    "{" * 2 + " db " + "}" * 2: "FJ_LACARE_SWAT_MOCK",
    "{" * 2 + " schema " + "}" * 2: "SWAT_RELEASE_POC_{{ env }}",
}

def main(session, step, run_id):
    if not re.fullmatch(r"step[0-9a-z_]+", step):
        raise ValueError("invalid step name")
    sha = session.sql(f"SELECT COMMIT_SHA FROM {SCHEMA}.RUN_LOG WHERE RUN_ID = ?", params=[run_id]).collect()[0][0]
    path = f"{REPO}/commits/{sha}/steps/{step}.sql"
    text = session.file.get_stream(path).read().decode("utf-8")
    for token, value in TOKENS.items():
        text = text.replace(token, value)
    n = 0
    for stmt, _ in split_statements(io.StringIO(text), remove_comments=True):
        if stmt.strip():
            session.sql(stmt).collect()
            n += 1
    session.sql(f"UPDATE {SCHEMA}.RUN_LOG SET STATUS = 'SUCCESS' WHERE RUN_ID = ?", params=[run_id]).collect()
    return f"{step}: {n} statements from commit {sha[:8]}"
$$;
