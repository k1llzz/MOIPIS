-- =====================================================================
-- 07. Примеры взаимодействующих процессов (задание 3-1-2).
-- Выполняется из app/db/seed.py после 03_process_templates.sql. Идемпотентен.
--
-- Пример 1. Сводный приказ (роль «Состав», событие «Назначение»):
--   кадровые заявки включаются в сводный приказ; приказ направляется на утверждение
--   только когда ВСЕ заявки состава включены (синхронизация сторожевым условием с
--   квантором ДляВсех); утверждение/отклонение асинхронно рассылается заявкам
--   состава (SIGNAL); приказ завершается после завершения всех заявок (слияние).
-- Пример 2. Перевод с визированием (разветвление — слияние):
--   при взятии заявки на перевод на проверку порождаются два параллельных
--   подпроцесса виз (FORK); приказ можно сформировать, только когда обе визы
--   получены (слияние); отказ в визе асинхронно возвращает заявку (SIGNAL_OWNER).
-- =====================================================================

-- ---------- Справочники ----------
SELECT * FROM ins_type_state('Включена в сводный приказ', 'INCL');
SELECT * FROM ins_type_state('Формирование состава',      'FORM');
SELECT * FROM ins_type_state('Ожидает визы',              'VISA');
SELECT * FROM ins_type_state('Виза получена',             'VOK');
SELECT * FROM ins_type_state('Виза отклонена',            'VNO');

SELECT * FROM ins_decision('Включить в сводный приказ', 'Вкл.',    'include');
SELECT * FROM ins_decision('Направить на утверждение',  'Напр.',   'send_to_approval');
SELECT * FROM ins_decision('Согласовать (виза)',         'Виза+',   'visa_ok');
SELECT * FROM ins_decision('Отказать в визе',            'Виза-',   'visa_no');
UPDATE type_decision SET is_system = 1 WHERE code = 'include';

SELECT * FROM ins_class_param('summary_order', 'order_title', 'text');

DO $$
DECLARE
    v_hr INTEGER; t1 INTEGER; t3 INTEGER; t4 INTEGER; t5 INTEGER; t6 INTEGER;
    s_draft INTEGER; s_sent INTEGER; s_hr INTEGER; s_ret INTEGER; s_mng INTEGER; s_appr INTEGER;
    s_rej INTEGER; s_done INTEGER; s_incl INTEGER; s_form INTEGER; s_visa INTEGER; s_vok INTEGER; s_vno INTEGER;
    d_return INTEGER; d_order INTEGER; d_approve INTEGER; d_reject INTEGER; d_complete INTEGER;
    d_include INTEGER; d_send INTEGER; d_vok INTEGER; d_vno INTEGER;
    g_hr INTEGER; g_mng INTEGER; g_adm INTEGER;
    r_sost INTEGER; r_cur INTEGER; r_new INTEGER;
    p_par INTEGER; st INTEGER;
BEGIN
    SELECT id_state INTO s_draft FROM type_state WHERE name = 'Черновик';
    SELECT id_state INTO s_sent  FROM type_state WHERE name = 'Отправлена';
    SELECT id_state INTO s_hr    FROM type_state WHERE name = 'На проверке у кадрового отдела';
    SELECT id_state INTO s_ret   FROM type_state WHERE name = 'Возвращена на доработку';
    SELECT id_state INTO s_mng   FROM type_state WHERE name = 'На утверждении у руководителя';
    SELECT id_state INTO s_appr  FROM type_state WHERE name = 'Утверждена';
    SELECT id_state INTO s_rej   FROM type_state WHERE name = 'Отклонена';
    SELECT id_state INTO s_done  FROM type_state WHERE name = 'Завершена';
    SELECT id_state INTO s_incl  FROM type_state WHERE name = 'Включена в сводный приказ';
    SELECT id_state INTO s_form  FROM type_state WHERE name = 'Формирование состава';
    SELECT id_state INTO s_visa  FROM type_state WHERE name = 'Ожидает визы';
    SELECT id_state INTO s_vok   FROM type_state WHERE name = 'Виза получена';
    SELECT id_state INTO s_vno   FROM type_state WHERE name = 'Виза отклонена';

    SELECT id_dec INTO d_return   FROM type_decision WHERE code = 'return';
    SELECT id_dec INTO d_order    FROM type_decision WHERE code = 'make_order';
    SELECT id_dec INTO d_approve  FROM type_decision WHERE code = 'approve';
    SELECT id_dec INTO d_reject   FROM type_decision WHERE code = 'reject';
    SELECT id_dec INTO d_complete FROM type_decision WHERE code = 'complete';
    SELECT id_dec INTO d_include  FROM type_decision WHERE code = 'include';
    SELECT id_dec INTO d_send     FROM type_decision WHERE code = 'send_to_approval';
    SELECT id_dec INTO d_vok      FROM type_decision WHERE code = 'visa_ok';
    SELECT id_dec INTO d_vno      FROM type_decision WHERE code = 'visa_no';

    SELECT id_gr INTO g_hr  FROM gr_person WHERE role_name = 'hr';
    SELECT id_gr INTO g_mng FROM gr_person WHERE role_name = 'manager';
    SELECT id_gr INTO g_adm FROM gr_person WHERE role_name = 'admin';

    SELECT id_type_pr INTO v_hr FROM type_process WHERE name = 'Процессы кадрового документооборота';
    SELECT id_type_pr INTO t1   FROM type_process WHERE name = 'Согласование кадровой заявки с приказом';
    SELECT o_id INTO p_par FROM ins_predicat(NULL, NULL, 1::SMALLINT);

    -- ================================================================
    -- Шаблон 1 расширяется состоянием «Включена в сводный приказ».
    -- Вход — только системным решением «Включить» (событие «Назначение»),
    -- выход — сигналами сводного приказа «Утвердить»/«Отклонить».
    -- К состоянию нет доступа ни у одной группы: решения в нем принимает только событие.
    -- ================================================================
    PERFORM ins_state(t1, s_incl);
    PERFORM ins_state_decision(t1, s_sent, d_include);
    PERFORM ins_state_decision(t1, s_hr,   d_include);
    PERFORM ins_state_decision(t1, s_incl, d_approve);
    PERFORM ins_state_decision(t1, s_incl, d_reject);
    PERFORM ins_formula(t1, s_incl, 1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t1, s_incl, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_include, NULL)));
    PERFORM ins_formula(t1, s_incl, 2, 1, (SELECT o_id FROM ins_predicat(s_hr, NULL, NULL)));
    PERFORM ins_formula(t1, s_incl, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_include, NULL)));
    PERFORM ins_formula(t1, s_appr, 2, 1, (SELECT o_id FROM ins_predicat(s_incl, NULL, NULL)));
    PERFORM ins_formula(t1, s_appr, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_approve, NULL)));
    PERFORM ins_formula(t1, s_rej,  2, 1, (SELECT o_id FROM ins_predicat(s_incl, NULL, NULL)));
    PERFORM ins_formula(t1, s_rej,  2, 2, (SELECT o_id FROM ins_predicat(NULL, d_reject, NULL)));

    -- ================================================================
    -- Шаблон 3. Сводный приказ (класс summary_order)
    -- ================================================================
    SELECT o_id INTO t3 FROM ins_type_process('Сводный приказ', v_hr, 'summary_order', 1, 1::SMALLINT,
        'Формирование состава -> утверждение руководителем -> исполнение заявок состава -> завершение');
    PERFORM ins_state(t3, s_form, 1::SMALLINT, 0::SMALLINT);
    PERFORM ins_state(t3, s_mng);
    PERFORM ins_state(t3, s_appr);
    PERFORM ins_state(t3, s_rej);
    PERFORM ins_state(t3, s_done, 0::SMALLINT, 1::SMALLINT);
    PERFORM ins_state_decision(t3, s_form, d_send);
    PERFORM ins_state_decision(t3, s_mng,  d_approve);
    PERFORM ins_state_decision(t3, s_mng,  d_reject);
    PERFORM ins_state_decision(t3, s_appr, d_complete);
    PERFORM ins_state_decision(t3, s_rej,  d_complete);
    PERFORM ins_access_state(t3, s_form, g_hr);
    PERFORM ins_access_state(t3, s_mng,  g_mng);
    PERFORM ins_access_state(t3, s_appr, g_hr);
    PERFORM ins_access_state(t3, s_rej,  g_hr);
    FOR st IN SELECT id_state FROM state WHERE id_type_pr = t3 LOOP
        PERFORM ins_access_state(t3, st, g_adm);
    END LOOP;

    -- Роль «Состав»: назначение в состоянии «Формирование состава»,
    -- участнику асинхронно посылается системное решение «Включить в сводный приказ».
    SELECT o_id INTO r_sost FROM ins_role('Состав', 'MEMBER', t3, NULL, NULL, s_form, d_include, 1, 50);

    -- -> На утверждении: TS=Формирование and TR=Направить and PAR=1 and ДляВсех(Состав): TS=Включена
    PERFORM ins_formula(t3, s_mng, 1, 1, (SELECT o_id FROM ins_predicat(s_form, NULL, NULL)));
    PERFORM ins_formula(t3, s_mng, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_send, NULL)));
    PERFORM ins_formula(t3, s_mng, 1, 3, p_par);
    PERFORM ins_formula(t3, s_mng, 1, 4, (SELECT o_id FROM ins_predicat_ex(s_incl, NULL, NULL, r_sost, 'ALL', '=')));
    PERFORM ins_formula(t3, s_appr, 1, 1, (SELECT o_id FROM ins_predicat(s_mng, NULL, NULL)));
    PERFORM ins_formula(t3, s_appr, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_approve, NULL)));
    PERFORM ins_formula(t3, s_rej,  1, 1, (SELECT o_id FROM ins_predicat(s_mng, NULL, NULL)));
    PERFORM ins_formula(t3, s_rej,  1, 2, (SELECT o_id FROM ins_predicat(NULL, d_reject, NULL)));
    -- -> Завершена (слияние): (TS=Утверждена or TS=Отклонена) and TR=Завершить and ДляВсех(Состав): TS=Завершена
    PERFORM ins_formula(t3, s_done, 1, 1, (SELECT o_id FROM ins_predicat(s_appr, NULL, NULL)));
    PERFORM ins_formula(t3, s_done, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_complete, NULL)));
    PERFORM ins_formula(t3, s_done, 1, 3, (SELECT o_id FROM ins_predicat_ex(s_done, NULL, NULL, r_sost, 'ALL', '=')));
    PERFORM ins_formula(t3, s_done, 2, 1, (SELECT o_id FROM ins_predicat(s_rej, NULL, NULL)));
    PERFORM ins_formula(t3, s_done, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_complete, NULL)));
    PERFORM ins_formula(t3, s_done, 2, 3, (SELECT o_id FROM ins_predicat_ex(s_done, NULL, NULL, r_sost, 'ALL', '=')));
    -- Асинхронные сигналы заявкам состава
    PERFORM ins_state_action(t3, s_appr, 1, 'SIGNAL', r_sost, d_approve);
    PERFORM ins_state_action(t3, s_rej,  1, 'SIGNAL', r_sost, d_reject);

    -- ================================================================
    -- Шаблоны 5 и 6. Визы руководителей (подпроцессы перевода)
    -- ================================================================
    SELECT o_id INTO t5 FROM ins_type_process('Виза руководителя текущего подразделения', v_hr, NULL, 10, 1::SMALLINT,
        'Подпроцесс перевода: виза руководителя подразделения, из которого переводится сотрудник');
    SELECT o_id INTO t6 FROM ins_type_process('Виза руководителя нового подразделения', v_hr, NULL, 10, 1::SMALLINT,
        'Подпроцесс перевода: виза руководителя подразделения, в которое переводится сотрудник');
    FOREACH st IN ARRAY ARRAY[t5, t6] LOOP
        PERFORM ins_state(st, s_visa, 1::SMALLINT, 0::SMALLINT);
        PERFORM ins_state(st, s_vok, 0::SMALLINT, 1::SMALLINT);
        PERFORM ins_state(st, s_vno, 0::SMALLINT, 1::SMALLINT);
        PERFORM ins_state_decision(st, s_visa, d_vok);
        PERFORM ins_state_decision(st, s_visa, d_vno);
        PERFORM ins_access_state(st, s_visa, g_mng);
        PERFORM ins_access_state(st, s_visa, g_adm);
        PERFORM ins_formula(st, s_vok, 1, 1, (SELECT o_id FROM ins_predicat(s_visa, NULL, NULL)));
        PERFORM ins_formula(st, s_vok, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_vok, NULL)));
        PERFORM ins_formula(st, s_vno, 1, 1, (SELECT o_id FROM ins_predicat(s_visa, NULL, NULL)));
        PERFORM ins_formula(st, s_vno, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_vno, NULL)));
        -- Отказ в визе: асинхронно вернуть заявку-владельца на доработку
        PERFORM ins_state_action(st, s_vno, 1, 'SIGNAL_OWNER', NULL, d_return);
    END LOOP;

    -- ================================================================
    -- Шаблон 4. Согласование перевода с визированием — формируется по прототипу (шаблон 1)
    -- ================================================================
    PERFORM copy_type_process(t1, 'Согласование перевода с визированием', 'transfer');
    SELECT id_type_pr INTO t4 FROM type_process WHERE name = 'Согласование перевода с визированием';
    UPDATE type_process SET descr = 'Копия шаблона 1: проверка кадрами с параллельными визами двух руководителей -> приказ'
    WHERE id_type_pr = t4;
    -- перевод не включается в сводный приказ и не идет на приказ минуя проверку
    DELETE FROM state WHERE id_type_pr = t4 AND id_state = s_incl;
    DELETE FROM decision WHERE id_type_pr = t4 AND id_dec = d_include;
    DELETE FROM decision WHERE id_type_pr = t4 AND id_state = s_sent AND id_dec = d_order;
    DELETE FROM formula WHERE id_type_pr = t4 AND id_next_state = s_mng AND num_dis = 1;

    SELECT o_id INTO r_cur FROM ins_role('Виза_текущего_руководителя', 'SUBPROCESS', t4, NULL, t5, NULL, NULL, 1, 1);
    SELECT o_id INTO r_new FROM ins_role('Виза_нового_руководителя',   'SUBPROCESS', t4, NULL, t6, NULL, NULL, 1, 1);
    -- Разветвление при входе в «На проверке у кадрового отдела»
    PERFORM ins_state_action(t4, s_hr, 1, 'FORK', r_cur, NULL);
    PERFORM ins_state_action(t4, s_hr, 2, 'FORK', r_new, NULL);
    -- Слияние: приказ формируется, только когда обе визы получены
    PERFORM ins_formula(t4, s_mng, 2, 4, (SELECT o_id FROM ins_predicat_ex(s_vok, NULL, NULL, r_cur, 'ALL', '=')));
    PERFORM ins_formula(t4, s_mng, 2, 5, (SELECT o_id FROM ins_predicat_ex(s_vok, NULL, NULL, r_new, 'ALL', '=')));
END $$;
