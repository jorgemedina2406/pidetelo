-- ============================================================================
-- MIGRACIÓN 031: Verificación Profesional de Identidad (KYC) para Riders
-- Idempotente y segura para ejecutar múltiples veces en Supabase SQL Editor.
-- ============================================================================

ALTER TABLE public.riders
  ADD COLUMN IF NOT EXISTS is_certified BOOLEAN DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS verification_status TEXT DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS verification_score INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS id_document_url TEXT,
  ADD COLUMN IF NOT EXISTS selfie_url TEXT,
  ADD COLUMN IF NOT EXISTS certified_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS ai_verification_report JSONB,
  ADD COLUMN IF NOT EXISTS verification_notes TEXT,
  ADD COLUMN IF NOT EXISTS resubmission_count INTEGER DEFAULT 0;

CREATE INDEX IF NOT EXISTS idx_riders_verification_status
  ON public.riders (verification_status, is_certified);
