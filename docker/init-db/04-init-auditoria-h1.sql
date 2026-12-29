-- H1-Audit1: persistir el usuario final real (GSUSER) en created_by/modified_by, en vez del
-- usuario tecnico de la conexion del pool (gis_user). Ver docs/auditoria/auditoria-wfst-adfs-plugineta.md
-- (seccion 6) para el diseno completo - esto es el primer hito (sellar la fila propia), no la
-- tabla de historial completa (esa es un hito posterior, separado).
--
-- Requiere que el datastore.xml de cada store tenga "Session startup SQL" ejecutando
-- set_config('app.gsuser', '${GSUSER,anonimo}', false) al tomar una conexion del pool (ya
-- agregado en server/geoserver/data_dir/workspaces/*/*/datastore.xml).

CREATE SCHEMA IF NOT EXISTS auditoria;

CREATE OR REPLACE FUNCTION auditoria.sellar_editor() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  v_usuario text := NULLIF(current_setting('app.gsuser', true), '');
BEGIN
  -- QGIS/WFS-T manda created_at/created_by explicitos en NULL (no los omite), lo que pisa el
  -- DEFAULT de la columna - hay que sellarlos siempre aca, nunca confiar en el DEFAULT.
  IF TG_OP = 'INSERT' THEN
    NEW.created_by := COALESCE(v_usuario, current_user);
    NEW.created_at := now();
  END IF;
  NEW.modified_by := COALESCE(v_usuario, current_user);
  NEW.updated_at := now();
  RETURN NEW;
END $$;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT table_schema, table_name
    FROM information_schema.tables
    WHERE table_schema IN ('example_data', 'example_data_4326')
      AND table_type = 'BASE TABLE'
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ADD COLUMN IF NOT EXISTS modified_by character varying(100)',
                   r.table_schema, r.table_name);
    EXECUTE format('DROP TRIGGER IF EXISTS trg_sellar_editor ON %I.%I', r.table_schema, r.table_name);
    EXECUTE format('CREATE TRIGGER trg_sellar_editor BEFORE INSERT OR UPDATE ON %I.%I
                    FOR EACH ROW EXECUTE FUNCTION auditoria.sellar_editor()',
                   r.table_schema, r.table_name);
  END LOOP;
END $$;
