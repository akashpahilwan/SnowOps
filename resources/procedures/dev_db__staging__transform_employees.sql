DECLARE
    v_run_date DATE := :run_date;
    v_rows_inserted INTEGER := 0;
BEGIN
    MERGE INTO DEV_DB.STAGING.EMPLOYEES AS tgt
    USING (
        SELECT
            EMPID,
            FIRST_NAME,
            LAST_NAME,
            EMAIL,
            DEPARTMENT,
            JOBTITLE,
            SALARY,
            HIREDATE,
            MARITALDESC,
            FALSE        AS IS_DELETED,
            CURRENT_TIMESTAMP() AS LOADED_AT
        FROM DEV_DB.RAW.EMPLOYEES
        WHERE DATE(UPDATED_AT) = v_run_date
    ) AS src
    ON tgt.EMPID = src.EMPID
    WHEN MATCHED THEN UPDATE SET
        tgt.FIRST_NAME  = src.FIRST_NAME,
        tgt.LAST_NAME   = src.LAST_NAME,
        tgt.EMAIL       = src.EMAIL,
        tgt.DEPARTMENT  = src.DEPARTMENT,
        tgt.JOBTITLE    = src.JOBTITLE,
        tgt.SALARY      = src.SALARY,
        tgt.IS_DELETED  = src.IS_DELETED,
        tgt.LOADED_AT   = src.LOADED_AT
    WHEN NOT MATCHED THEN INSERT
        (EMPID, FIRST_NAME, LAST_NAME, EMAIL, DEPARTMENT, JOBTITLE, SALARY, HIREDATE, MARITALDESC, IS_DELETED, LOADED_AT)
    VALUES
        (src.EMPID, src.FIRST_NAME, src.LAST_NAME, src.EMAIL, src.DEPARTMENT, src.JOBTITLE, src.SALARY, src.HIREDATE, src.MARITALDESC, src.IS_DELETED, src.LOADED_AT);

    v_rows_inserted := SQLROWCOUNT;
    RETURN 'Transformed ' || v_rows_inserted || ' rows for ' || v_run_date;
END;
