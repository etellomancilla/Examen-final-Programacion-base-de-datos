-- EVALUACION FINAL TRANSVERSAL - SEMANA 9 - Sistema de Asignacion de Becas de Perfeccionamiento Docente
show user
-- Configurar formato de fecha para la sesion
ALTER SESSION SET NLS_DATE_FORMAT='DD/MM/YYYY';


-- LIMPIEZA DE OBJETOS PL/SQL EXISTENTES

-- Eliminar el procedimiento almacenado principal
BEGIN
    EXECUTE IMMEDIATE 'DROP PROCEDURE SP_PROCESAR_POSTULANTES';
EXCEPTION
    WHEN OTHERS THEN NULL; 
END;
/

-- Eliminar el trigger de resultado de postulacion
BEGIN
    EXECUTE IMMEDIATE 'DROP TRIGGER TRG_RESULTADO_POSTULACION';
EXCEPTION
    WHEN OTHERS THEN NULL;
END;
/

-- Eliminar el package de puntaje extra
BEGIN
    EXECUTE IMMEDIATE 'DROP PACKAGE PKG_PUNTAJE_EXTRA';
EXCEPTION
    WHEN OTHERS THEN NULL;
END;
/

-- Eliminar la funcion de puntaje por experiencia
BEGIN
    EXECUTE IMMEDIATE 'DROP FUNCTION FN_PTJE_EXPERIENCIA';
EXCEPTION
    WHEN OTHERS THEN NULL;
END;
/

-- Eliminar la funcion de puntaje por pais
BEGIN
    EXECUTE IMMEDIATE 'DROP FUNCTION FN_PTJE_PAIS';
EXCEPTION
    WHEN OTHERS THEN NULL;
END;
/

-- FUNCION ALMACENADA - FN_PTJE_EXPERIENCIA - (Regla de Negocio 1.1)
-- funcion que calcula el puntaje por anos de experiencia del postulante en educacion publica.

CREATE OR REPLACE FUNCTION FN_PTJE_EXPERIENCIA(
    p_numrun IN NUMBER  
) RETURN NUMBER
IS
    v_fecha_contrato DATE;
    v_annos_exp      NUMBER;
    v_ptje           NUMBER;
    v_error_msg      VARCHAR2(250);
BEGIN
    -- Obtener la fecha de contrato mas antigua del postulante
    SELECT MIN(fecha_contrato)
    INTO v_fecha_contrato
    FROM ANTECEDENTES_LABORALES
    WHERE numrun = p_numrun;

    -- Calcular anos de experiencia a la fecha actual 
    v_annos_exp := TRUNC(MONTHS_BETWEEN(SYSDATE, v_fecha_contrato) / 12);

    -- Obtener puntaje segun rango de anios
    SELECT ptje_experiencia
    INTO v_ptje
    FROM PTJE_ANNOS_EXPERIENCIA
    WHERE v_annos_exp BETWEEN rango_annos_ini AND rango_annos_ter;

    RETURN v_ptje;
EXCEPTION
    -- Controlar error si no se encuentra informacion y retornar 0
    WHEN NO_DATA_FOUND THEN
        v_error_msg := 'ORA-01403: No se ha encontrado ningun dato';
        INSERT INTO ERROR_PROCESO (id_error, rutina_error, mensaje_error)
        VALUES (SEQ_ERROR.NEXTVAL, 'FN_PTJE_EXPERIENCIA', v_error_msg);
        RETURN 0;
    WHEN OTHERS THEN
        v_error_msg := SUBSTR(SQLERRM, 1, 250);
        INSERT INTO ERROR_PROCESO (id_error, rutina_error, mensaje_error)
        VALUES (SEQ_ERROR.NEXTVAL, 'FN_PTJE_EXPERIENCIA', v_error_msg);
        RETURN 0;
END FN_PTJE_EXPERIENCIA;
/

-- FUNCION ALMACENADA - FN_PTJE_PAIS - (Regla de Negocio 1.2)
-- funcion que calcula el puntaje asociado al pais de la institucion que imparte el programa de pasantia al que postulo el docente.

CREATE OR REPLACE FUNCTION FN_PTJE_PAIS(
    p_numrun IN NUMBER  
) RETURN NUMBER
IS
    v_ptje NUMBER;
    v_error_msg VARCHAR2(250);
BEGIN
    -- Obtener el puntaje del pais asociado a la institucion postulada
    SELECT pp.ptje_pais
    INTO v_ptje
    FROM POSTULACION_PASANTIA_PERFEC ppp
        JOIN PASANTIA_PERFECCIONAMIENTO pa ON ppp.cod_programa = pa.cod_programa
        JOIN INSTITUCION i ON pa.cod_inst = i.cod_inst
        JOIN PTJE_PAIS_POSTULA pp ON i.cod_pais = pp.cod_pais
    WHERE ppp.numrun = p_numrun;

    RETURN v_ptje;
EXCEPTION
    -- Controlar error si no se encuentra informacion y retornar 0
    WHEN NO_DATA_FOUND THEN
        v_error_msg := 'ORA-01403: No se ha encontrado ningun dato';
        INSERT INTO ERROR_PROCESO (id_error, rutina_error, mensaje_error)
        VALUES (SEQ_ERROR.NEXTVAL, 'FN_PTJE_PAIS', v_error_msg);
        RETURN 0;
    WHEN OTHERS THEN
        v_error_msg := SUBSTR(SQLERRM, 1, 250);
        INSERT INTO ERROR_PROCESO (id_error, rutina_error, mensaje_error)
        VALUES (SEQ_ERROR.NEXTVAL, 'FN_PTJE_PAIS', v_error_msg);
        RETURN 0;
END FN_PTJE_PAIS;
/

-- PACKAGE PKG_PUNTAJE_EXTRA - (Regla de Negocio 1.3) package que contiene:
-- 1) Una variable publica (v_ptje_extra) para almacenar el
--    puntaje extra calculado por la funcion.
-- 2) Una funcion publica (FN_PUNTAJE_EXTRA) que calcula el
--    puntaje adicional para postulantes que:
--    - Trabajan en MAS DE UN establecimiento de educacion
--    - Y que ademas trabajan MAS DE 30 horas semanales en total

-- Especificacion del Package)
CREATE OR REPLACE PACKAGE PKG_PUNTAJE_EXTRA AS
    -- Variable publica para almacenar el puntaje extra calculado
    v_ptje_extra NUMBER := 0;

    -- Funcion publica para calcular el puntaje extra
    FUNCTION FN_PUNTAJE_EXTRA(
        p_numrun     IN NUMBER,
        p_ptje_exp   IN NUMBER,
        p_ptje_pais  IN NUMBER,
        p_porcentaje IN NUMBER
    ) RETURN NUMBER;

END PKG_PUNTAJE_EXTRA;
/

-- Cuerpo del Package
CREATE OR REPLACE PACKAGE BODY PKG_PUNTAJE_EXTRA AS

    FUNCTION FN_PUNTAJE_EXTRA(
        p_numrun     IN NUMBER,
        p_ptje_exp   IN NUMBER,
        p_ptje_pais  IN NUMBER,
        p_porcentaje IN NUMBER
    ) RETURN NUMBER
    IS
        v_cant_establecimientos NUMBER;  
        v_total_horas           NUMBER;  
    BEGIN
        -- Obtener la cantidad de establecimientos y el total de horas semanales del postulante desde ANTECEDENTES_LABORALES
        SELECT COUNT(*), NVL(SUM(horas_semanales), 0)
        INTO v_cant_establecimientos, v_total_horas
        FROM ANTECEDENTES_LABORALES
        WHERE numrun = p_numrun;

        -- Verificar si cumple ambas condiciones:
        -- a) Trabaja en MAS DE UN establecimiento 
        -- b) Total de horas semanales es MAYOR A 30
        IF v_cant_establecimientos > 1 AND v_total_horas > 30 THEN
            -- Calcular puntaje extra: porcentaje * (ptje_experiencia + ptje_pais)
            v_ptje_extra := ROUND((p_porcentaje / 100) * (p_ptje_exp + p_ptje_pais));
            RETURN v_ptje_extra;
        ELSE
            v_ptje_extra := 0;
            RETURN 0;
        END IF;
    END FN_PUNTAJE_EXTRA;

END PKG_PUNTAJE_EXTRA;
/

-- TRIGGER TRG_RESULTADO_POSTULACION
-- trigger que se activa automaticamente al insertar registros en la tabla DETALLE_PUNTAJE_POSTULACION.
-- Por cada registro insertado, el trigger:
-- 1) Calcula el puntaje final 
-- 2) Determina si el postulante quedo SELECCIONADO o NO SELECCIONADO segun si el puntaje final >= 2500
-- 3) Inserta el resultado en la tabla RESULTADO_POSTULACION
CREATE OR REPLACE TRIGGER TRG_RESULTADO_POSTULACION
    AFTER INSERT ON DETALLE_PUNTAJE_POSTULACION
    FOR EACH ROW
DECLARE
    v_ptje_final NUMBER;       
    v_resultado  VARCHAR2(20); 
BEGIN
    -- puntaje final= ptje_annos_exp (regla 1.1) + ptje_pais_postula (regla 1.2) + ptje_extra (regla 1.3)
    v_ptje_final := :NEW.ptje_annos_exp + :NEW.ptje_pais_postula + :NEW.ptje_extra;
    -- Si puntaje final >= 2500 -> SELECCIONADO
    -- Si puntaje final < 2500  -> NO SELECCIONADO
    IF v_ptje_final >= 2500 THEN
        v_resultado := 'SELECCIONADO';
    ELSE
        v_resultado := 'NO SELECCIONADO';
    END IF;
    INSERT INTO RESULTADO_POSTULACION (run_postulante, ptje_final_post, resultado_post)
    VALUES (:NEW.run_postulante, v_ptje_final, v_resultado);

END TRG_RESULTADO_POSTULACION;
/

-- PROCEDIMIENTO ALMACENADO PRINCIPAL - SP_PROCESAR_POSTULANTES
-- Este procedimiento almacenado es el proceso principal que:
-- 1) TRUNCA las tablas resultantes (DETALLE_PUNTAJE_POSTULACION,
--    RESULTADO_POSTULACION, ERROR_PROCESO) en tiempo de ejecucion
-- 2) Procesa TODOS los postulantes a la beca
-- 3) Para cada postulante:
--    a) Formatea el RUN en formato XX.XXX.XXX-D
--    b) Obtiene el nombre completo del postulante
--    c) Calcula el puntaje por experiencia (FN_PTJE_EXPERIENCIA)
--    d) Calcula el puntaje por pais (FN_PTJE_PAIS)
--    e) Calcula el puntaje extra (PKG_PUNTAJE_EXTRA.FN_PUNTAJE_EXTRA)
-- 4) Inserta la informacion en DETALLE_PUNTAJE_POSTULACION
--    (lo cual activa el trigger TRG_RESULTADO_POSTULACION)
-- 5) La informacion se almacena ordenada por el RUN del postulante
CREATE OR REPLACE PROCEDURE SP_PROCESAR_POSTULANTES(
    p_porcentaje IN NUMBER  
) AS
    -- Cursor que recorre todos los postulantes que tienen una postulacion vigente a un programa de pasantia
    CURSOR c_postulantes IS
        SELECT DISTINCT ap.numrun, ap.dvrun,
               ap.pnombre, ap.snombre, ap.apaterno, ap.amaterno
        FROM ANTECEDENTES_PERSONALES ap
            JOIN POSTULACION_PASANTIA_PERFEC ppp ON ap.numrun = ppp.numrun
        ORDER BY ap.numrun;

    -- Variables locales para el procesamiento
    v_numrun_str  VARCHAR2(8);   
    v_run_fmt     VARCHAR2(13);  
    v_nombre      VARCHAR2(60);  
    v_ptje_exp    NUMBER;        
    v_ptje_pais   NUMBER;        
    v_ptje_extra  NUMBER;        

BEGIN
    
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESULTADO_POSTULACION';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTAJE_POSTULACION';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE ERROR_PROCESO';

    FOR r IN c_postulantes LOOP

        -- Formatear el RUN del postulante
        v_numrun_str := LPAD(TO_CHAR(r.numrun), 8, '0');
        v_run_fmt := SUBSTR(v_numrun_str, 1, 2) || '.' ||
                     SUBSTR(v_numrun_str, 3, 3) || '.' ||
                     SUBSTR(v_numrun_str, 6, 3) || '-' ||
                     r.dvrun;

        -- Construir el nombre completo del postulante
        v_nombre := r.pnombre || ' ' || r.snombre || ' ' ||
                    r.apaterno || ' ' || r.amaterno;

        -- Obtener puntaje por anos de experiencia
        v_ptje_exp := FN_PTJE_EXPERIENCIA(r.numrun);

        -- Obtener puntaje por pais de postulacion

        v_ptje_pais := FN_PTJE_PAIS(r.numrun);

        -- Obtener puntaje extra
        v_ptje_extra := PKG_PUNTAJE_EXTRA.FN_PUNTAJE_EXTRA(
                            r.numrun, v_ptje_exp, v_ptje_pais, p_porcentaje);

        -- Paso 2.6: Insertar en DETALLE_PUNTAJE_POSTULACION
        INSERT INTO DETALLE_PUNTAJE_POSTULACION
            (run_postulante, nombre_postulante, ptje_annos_exp,
             ptje_pais_postula, ptje_extra)
        VALUES
            (v_run_fmt, v_nombre, v_ptje_exp, v_ptje_pais, v_ptje_extra);

    END LOOP;

    -- Confirmar todas las transacciones (COMMIT)
    COMMIT;

    -- Mensaje informativo de finalizacion del proceso
    DBMS_OUTPUT.PUT_LINE('PROCESO FINALIZADO EXITOSAMENTE');
    DBMS_OUTPUT.PUT_LINE('Porcentaje aplicado para puntaje extra: ' || p_porcentaje || '%');
    DBMS_OUTPUT.PUT_LINE('- - - - - - - - - - - - - - - - - - - - -');

END SP_PROCESAR_POSTULANTES;
/

-- EJECUCION DEL PROCESO

SET SERVEROUTPUT ON;

-- Definir la variable bind para el porcentaje parametrico
-- El valor 35 representa el 35% segun la regla de negocio 1.3
VARIABLE v_porcentaje NUMBER;
EXEC :v_porcentaje := 35;

-- Ejecutar el procedimiento almacenado principal usando la variable bind como parametro de entrada
EXEC SP_PROCESAR_POSTULANTES(:v_porcentaje);


-- CONSULTAS DE VERIFICACION
-- =====================================================
-- Estas consultas permiten verificar los resultados
-- generados por el proceso en las tres tablas resultantes.
-- =====================================================

-- Consulta 1: Detalle del puntaje de cada postulante
-- Muestra: RUN, nombre, puntaje experiencia, puntaje pais, puntaje extra
PROMPT ================================================
PROMPT TABLA: DETALLE_PUNTAJE_POSTULACION
PROMPT ================================================
SELECT run_postulante,
       nombre_postulante,
       ptje_annos_exp,
       ptje_pais_postula,
       ptje_extra
FROM DETALLE_PUNTAJE_POSTULACION
ORDER BY run_postulante;

-- Consulta 2: Resultado de la postulacion de cada postulante
-- Muestra: RUN, puntaje final, resultado (SELECCIONADO / NO SELECCIONADO)
PROMPT ================================================
PROMPT TABLA: RESULTADO_POSTULACION
PROMPT ================================================
SELECT run_postulante,
       ptje_final_post,
       resultado_post
FROM RESULTADO_POSTULACION
ORDER BY run_postulante;

-- Consulta 3: Errores ocurridos durante el procesamiento
-- Muestra: ID error, rutina donde ocurrio, mensaje de error
PROMPT ================================================
PROMPT TABLA: ERROR_PROCESO
PROMPT ================================================
SELECT id_error,
       rutina_error,
       mensaje_error
FROM ERROR_PROCESO
ORDER BY id_error;


-- =====================================================
-- FIN DEL SCRIPT PL/SQL
-- =====================================================