SELECT
    s.EMPID,
    s.FIRST_NAME || ' ' || s.LAST_NAME                          AS FULL_NAME,
    DEV_DB.RAW.UDF_MASK_EMAIL(s.EMAIL)                         AS EMAIL_MASKED,
    s.DEPARTMENT,
    CASE
        WHEN s.DEPARTMENT IN ('Engineering', 'Product', 'Data') THEN 'Technology'
        WHEN s.DEPARTMENT IN ('Sales', 'Marketing')             THEN 'Revenue'
        ELSE 'Operations'
    END                                                          AS DEPARTMENT_GROUP,
    s.JOBTITLE,
    CASE
        WHEN s.SALARY < 60000  THEN 'L1'
        WHEN s.SALARY < 90000  THEN 'L2'
        WHEN s.SALARY < 130000 THEN 'L3'
        ELSE                        'L4'
    END                                                          AS SALARY_BAND,
    DATEDIFF('year', s.HIREDATE, CURRENT_DATE())                AS TENURE_YEARS,
    s.LOADED_AT
FROM DEV_DB.STAGING.EMPLOYEES s
WHERE s.IS_DELETED = FALSE
