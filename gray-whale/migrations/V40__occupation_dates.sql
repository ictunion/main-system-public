ALTER TABLE occupations
    ADD COLUMN start_on DATE,
    ADD COLUMN start_precision TEXT,
    ADD COLUMN end_on DATE,
    ADD COLUMN end_precision TEXT;

-- Every existing row starts in the month it was created; members fix it later
UPDATE occupations
SET start_on = date_trunc('month', created_at)::date
  , start_precision = 'month';

ALTER TABLE occupations
    ALTER COLUMN start_on SET NOT NULL,
    ALTER COLUMN start_on SET DEFAULT date_trunc('month', now())::date,
    ALTER COLUMN start_precision SET NOT NULL,
    ALTER COLUMN start_precision SET DEFAULT 'month',
    ADD CONSTRAINT occupations_start_precision
        CHECK (start_precision IN ('year', 'month')),
    ADD CONSTRAINT occupations_end_precision
        CHECK ((end_on IS NULL) = (end_precision IS NULL)
               AND end_precision IN ('year', 'month'));

COMMENT ON COLUMN occupations.start_on IS 'First day of the period the job started in; start_precision says whether the period is a year or a month. Defaults to the current month.';
COMMENT ON COLUMN occupations.start_precision IS '"year" or "month": how much of start_on is known.';
COMMENT ON COLUMN occupations.end_on IS 'First day of the period the job ended in, precision in end_precision. Null means the job is ongoing.';
COMMENT ON COLUMN occupations.end_precision IS '"year" or "month"; null exactly when end_on is null.';
COMMENT ON COLUMN occupations.source IS 'Where this occupation record came from: "application" (filled during registration), "orca" (added by admins on the member detail page) or "member-panel" (added by the member in the members panel)';
