def udf_get_salary_band(salary: float) -> str:
    if salary is None:
        return "UNKNOWN"
    if salary < 60_000:
        return "L1"
    if salary < 90_000:
        return "L2"
    if salary < 130_000:
        return "L3"
    return "L4"
