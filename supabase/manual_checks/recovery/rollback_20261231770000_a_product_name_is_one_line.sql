-- Quita la guardia. Los nombres ya ordenados se quedan como están.
drop trigger if exists trg_products_name_one_line on public.products;
drop function if exists public.product_name_is_one_line_v1();
