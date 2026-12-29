-- Comprobación de 20261230180000: cada línea se divide por cero si no se cumple.
select 1 / (to_regprocedure('public.assistant_available_funds_v1(numeric)') is null
            and to_regprocedure('public.cash_ahead_spend_internal(jsonb, numeric)') is null
            and to_regprocedure('public.assistant_available_funds_v2(numeric)') is not null)::integer as one_answer;
