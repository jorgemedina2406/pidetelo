-- ==============================================================================
-- DELIVERY HUB - MIGRACIÓN 030: FIX SUPABASE SECURITY ADVISOR (RLS + SEARCH_PATH)
-- Resuelve los 3 errores críticos (RLS Disabled in Public), 1 Info (categories)
-- y 2 warnings de Function Search Path sin romper mobile_app, rider_app ni web-app.
-- ==============================================================================

-- 1. public.subscription_plans (solo lectura pública; escrituras solo backend service_role)
ALTER TABLE IF EXISTS public.subscription_plans ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read subscription_plans" ON public.subscription_plans;
CREATE POLICY "Public read subscription_plans"
  ON public.subscription_plans
  FOR SELECT
  TO anon, authenticated
  USING (true);

-- 2. public.branch_inventory (solo lectura pública; escrituras/borrados solo backend service_role)
ALTER TABLE IF EXISTS public.branch_inventory ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read branch_inventory" ON public.branch_inventory;
CREATE POLICY "Public read branch_inventory"
  ON public.branch_inventory
  FOR SELECT
  TO anon, authenticated
  USING (true);

-- 3. public.rider_withdrawals
-- Compatible con rider_app (SELECT + INSERT), panel comercio web-app (SELECT + UPDATE + Realtime)
-- y backend (service_role). Bloquea DELETE público e inserciones inválidas.
ALTER TABLE IF EXISTS public.rider_withdrawals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Read rider_withdrawals" ON public.rider_withdrawals;
CREATE POLICY "Read rider_withdrawals"
  ON public.rider_withdrawals
  FOR SELECT
  TO anon, authenticated
  USING (true);

DROP POLICY IF EXISTS "Insert rider_withdrawals" ON public.rider_withdrawals;
CREATE POLICY "Insert rider_withdrawals"
  ON public.rider_withdrawals
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    rider_id IS NOT NULL
    AND amount > 0
    AND status = 'pending'
  );

DROP POLICY IF EXISTS "Update rider_withdrawals status" ON public.rider_withdrawals;
CREATE POLICY "Update rider_withdrawals status"
  ON public.rider_withdrawals
  FOR UPDATE
  TO anon, authenticated
  USING (id IS NOT NULL)
  WITH CHECK (
    status IN ('pending', 'approved', 'completed', 'rejected')
    AND amount > 0
  );

-- 4. public.categories (resuelve Info "RLS Enabled No Policy" y asegura joins en mobile_app)
ALTER TABLE IF EXISTS public.categories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read categories" ON public.categories;
CREATE POLICY "Public read categories"
  ON public.categories
  FOR SELECT
  TO anon, authenticated
  USING (true);

-- 5. Fijar search_path en funciones de triggers (cero cambio funcional)
DO $$
BEGIN
  IF to_regprocedure('public.handle_customer_cart_updated_at()') IS NOT NULL THEN
    ALTER FUNCTION public.handle_customer_cart_updated_at() SET search_path = public;
  END IF;
  IF to_regprocedure('public.fn_sync_tenant_rating_summary()') IS NOT NULL THEN
    ALTER FUNCTION public.fn_sync_tenant_rating_summary() SET search_path = public;
  END IF;
END $$;
