-- =====================================================================
-- 03. Подготовка примеров процессов: справочники, классификатор,
-- шаблоны процессов, ограничения на параметры объектов.
-- Скрипт идемпотентен: повторный запуск не создает дубликатов.
-- Выполняется из app/db/seed.py после заполнения document_types и roles.
-- =====================================================================

-- ---------- Справочник типовых состояний ----------
SELECT * FROM ins_type_state('Черновик',                        'DRAFT');
SELECT * FROM ins_type_state('Отправлена',                      'SENT');
SELECT * FROM ins_type_state('На проверке у кадрового отдела',  'HR');
SELECT * FROM ins_type_state('Возвращена на доработку',         'RET');
SELECT * FROM ins_type_state('На утверждении у руководителя',   'MNG');
SELECT * FROM ins_type_state('Утверждена',                      'APPR');
SELECT * FROM ins_type_state('Отклонена',                       'REJ');
SELECT * FROM ins_type_state('Завершена',                       'DONE');

-- ---------- Справочник типовых решений ----------
SELECT * FROM ins_decision('Отправить в кадровый отдел',  'Отпр.',   'submit');
SELECT * FROM ins_decision('Взять на проверку',           'Взять',   'take');
SELECT * FROM ins_decision('Вернуть на доработку',        'Вернуть', 'return');
SELECT * FROM ins_decision('Сформировать приказ',         'Приказ',  'make_order');
SELECT * FROM ins_decision('Утвердить приказ',            'Утв.',    'approve');
SELECT * FROM ins_decision('Отклонить приказ',            'Откл.',   'reject');
SELECT * FROM ins_decision('Завершить',                   'Заверш.', 'complete');
SELECT * FROM ins_decision('Принять к учету',             'Учет',    'accept');

-- ---------- Группы пользователей ----------
SELECT * FROM ins_gr_person('Сотрудники',              'employee');
SELECT * FROM ins_gr_person('Кадровый отдел',          'hr');
SELECT * FROM ins_gr_person('Руководители',            'manager');
SELECT * FROM ins_gr_person('Администраторы системы',  'admin');

-- ---------- Ограничения на параметры классов объектов ----------
SELECT * FROM ins_class_param('scheduled_vacation',   'start_date', 'date');
SELECT * FROM ins_class_param('scheduled_vacation',   'end_date',   'date');
SELECT * FROM ins_class_param('scheduled_vacation',   'days_count', 'number', 1::SMALLINT, 1, 365);
SELECT * FROM ins_class_param('unscheduled_vacation', 'start_date', 'date');
SELECT * FROM ins_class_param('unscheduled_vacation', 'end_date',   'date');
SELECT * FROM ins_class_param('unscheduled_vacation', 'days_count', 'number', 1::SMALLINT, 1, 365);
SELECT * FROM ins_class_param('unscheduled_vacation', 'reason',     'text');
SELECT * FROM ins_class_param('unpaid_vacation',      'start_date', 'date');
SELECT * FROM ins_class_param('unpaid_vacation',      'end_date',   'date');
SELECT * FROM ins_class_param('unpaid_vacation',      'days_count', 'number', 1::SMALLINT, 1, 365);
SELECT * FROM ins_class_param('unpaid_vacation',      'reason',     'text');
SELECT * FROM ins_class_param('sick_leave',           'sick_start_date', 'date');
SELECT * FROM ins_class_param('sick_leave',           'sick_end_date',   'date');
SELECT * FROM ins_class_param('sick_leave',           'attached_file',   'file');
SELECT * FROM ins_class_param('dismissal',            'dismissal_date', 'date');
SELECT * FROM ins_class_param('dismissal',            'reason',         'text');
SELECT * FROM ins_class_param('transfer',             'current_position',   'text');
SELECT * FROM ins_class_param('transfer',             'current_department', 'text');
SELECT * FROM ins_class_param('transfer',             'new_position',       'text');
SELECT * FROM ins_class_param('transfer',             'new_department',     'text');
SELECT * FROM ins_class_param('transfer',             'transfer_date',      'date');
SELECT * FROM ins_class_param('personal_data_change', 'data_type', 'text');
SELECT * FROM ins_class_param('personal_data_change', 'old_value', 'text');
SELECT * FROM ins_class_param('personal_data_change', 'new_value', 'text');
SELECT * FROM ins_class_param('personal_data_change', 'reason',    'text');
SELECT * FROM ins_class_param('order',                'order_date', 'date');

-- ---------- Классификатор процессов и шаблоны ----------
DO $$
DECLARE
    -- узлы классификатора и шаблоны
    v_root INTEGER; v_hr INTEGER; t1 INTEGER; t2 INTEGER;
    -- состояния
    s_draft INTEGER; s_sent INTEGER; s_hr INTEGER; s_ret INTEGER;
    s_mng INTEGER; s_appr INTEGER; s_rej INTEGER; s_done INTEGER;
    -- решения
    d_submit INTEGER; d_take INTEGER; d_return INTEGER; d_order INTEGER;
    d_approve INTEGER; d_reject INTEGER; d_complete INTEGER; d_accept INTEGER;
    -- группы
    g_emp INTEGER; g_hr INTEGER; g_mng INTEGER; g_adm INTEGER;
    -- предикаты
    p_par INTEGER;
    st INTEGER;
BEGIN
    SELECT id_state INTO s_draft FROM type_state WHERE name = 'Черновик';
    SELECT id_state INTO s_sent  FROM type_state WHERE name = 'Отправлена';
    SELECT id_state INTO s_hr    FROM type_state WHERE name = 'На проверке у кадрового отдела';
    SELECT id_state INTO s_ret   FROM type_state WHERE name = 'Возвращена на доработку';
    SELECT id_state INTO s_mng   FROM type_state WHERE name = 'На утверждении у руководителя';
    SELECT id_state INTO s_appr  FROM type_state WHERE name = 'Утверждена';
    SELECT id_state INTO s_rej   FROM type_state WHERE name = 'Отклонена';
    SELECT id_state INTO s_done  FROM type_state WHERE name = 'Завершена';

    SELECT id_dec INTO d_submit   FROM type_decision WHERE code = 'submit';
    SELECT id_dec INTO d_take     FROM type_decision WHERE code = 'take';
    SELECT id_dec INTO d_return   FROM type_decision WHERE code = 'return';
    SELECT id_dec INTO d_order    FROM type_decision WHERE code = 'make_order';
    SELECT id_dec INTO d_approve  FROM type_decision WHERE code = 'approve';
    SELECT id_dec INTO d_reject   FROM type_decision WHERE code = 'reject';
    SELECT id_dec INTO d_complete FROM type_decision WHERE code = 'complete';
    SELECT id_dec INTO d_accept   FROM type_decision WHERE code = 'accept';

    SELECT id_gr INTO g_emp FROM gr_person WHERE role_name = 'employee';
    SELECT id_gr INTO g_hr  FROM gr_person WHERE role_name = 'hr';
    SELECT id_gr INTO g_mng FROM gr_person WHERE role_name = 'manager';
    SELECT id_gr INTO g_adm FROM gr_person WHERE role_name = 'admin';

    -- Классификатор: Процесс_ЖЦ -> Процессы кадрового документооборота -> шаблоны
    SELECT o_id INTO v_root FROM ins_type_process('Процесс_ЖЦ', NULL, NULL, 1, 0::SMALLINT,
        'Корень классификатора: процессы жизненного цикла объектов');
    SELECT o_id INTO v_hr FROM ins_type_process('Процессы кадрового документооборота', v_root, NULL, 1, 0::SMALLINT,
        'Процессы обработки кадровых заявок сотрудников');

    -- ================================================================
    -- Шаблон 1. Согласование кадровой заявки с формированием приказа
    -- (общий шаблон для всех типов документов, кроме имеющих собственный)
    -- ================================================================
    SELECT o_id INTO t1 FROM ins_type_process('Согласование кадровой заявки с приказом', v_hr, NULL, 1, 1::SMALLINT,
        'Заявка -> проверка кадровым отделом -> приказ -> утверждение руководителем -> завершение');

    PERFORM ins_state(t1, s_draft, 1::SMALLINT, 0::SMALLINT);
    PERFORM ins_state(t1, s_sent);
    PERFORM ins_state(t1, s_hr);
    PERFORM ins_state(t1, s_ret);
    PERFORM ins_state(t1, s_mng);
    PERFORM ins_state(t1, s_appr);
    PERFORM ins_state(t1, s_rej);
    PERFORM ins_state(t1, s_done, 0::SMALLINT, 1::SMALLINT);

    -- Допустимые решения
    PERFORM ins_state_decision(t1, s_draft, d_submit);
    PERFORM ins_state_decision(t1, s_ret,   d_submit);
    PERFORM ins_state_decision(t1, s_sent,  d_take);
    PERFORM ins_state_decision(t1, s_sent,  d_return);
    PERFORM ins_state_decision(t1, s_sent,  d_order);
    PERFORM ins_state_decision(t1, s_hr,    d_return);
    PERFORM ins_state_decision(t1, s_hr,    d_order);
    PERFORM ins_state_decision(t1, s_mng,   d_approve);
    PERFORM ins_state_decision(t1, s_mng,   d_reject);
    PERFORM ins_state_decision(t1, s_appr,  d_complete);
    PERFORM ins_state_decision(t1, s_rej,   d_complete);

    -- Доступ к состояниям: черновик и доработка — автор (любая роль),
    -- проверка — кадры, утверждение — руководитель; администратор — везде.
    PERFORM ins_access_state(t1, s_draft, g_emp); PERFORM ins_access_state(t1, s_draft, g_hr);
    PERFORM ins_access_state(t1, s_draft, g_mng);
    PERFORM ins_access_state(t1, s_ret,   g_emp); PERFORM ins_access_state(t1, s_ret,   g_hr);
    PERFORM ins_access_state(t1, s_ret,   g_mng);
    PERFORM ins_access_state(t1, s_sent,  g_hr);
    PERFORM ins_access_state(t1, s_hr,    g_hr);
    PERFORM ins_access_state(t1, s_mng,   g_mng);
    PERFORM ins_access_state(t1, s_appr,  g_hr);
    PERFORM ins_access_state(t1, s_rej,   g_hr);
    FOR st IN SELECT id_state FROM state WHERE id_type_pr = t1 LOOP
        PERFORM ins_access_state(t1, st, g_adm);
    END LOOP;

    -- Сторожевые условия (ДНФ). Предикаты атомарные: состояния (TS), решения (TR), параметров (CHECK_ALL_PAR).
    SELECT o_id INTO p_par FROM ins_predicat(NULL, NULL, 1::SMALLINT);

    -- -> Отправлена: (TS=Черновик and TR=Отправить and PAR=1) or (TS=Доработка and TR=Отправить and PAR=1)
    PERFORM ins_formula(t1, s_sent, 1, 1, (SELECT o_id FROM ins_predicat(s_draft, NULL, NULL)));
    PERFORM ins_formula(t1, s_sent, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_submit, NULL)));
    PERFORM ins_formula(t1, s_sent, 1, 3, p_par);
    PERFORM ins_formula(t1, s_sent, 2, 1, (SELECT o_id FROM ins_predicat(s_ret, NULL, NULL)));
    PERFORM ins_formula(t1, s_sent, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_submit, NULL)));
    PERFORM ins_formula(t1, s_sent, 2, 3, p_par);
    -- -> На проверке: TS=Отправлена and TR=Взять на проверку
    PERFORM ins_formula(t1, s_hr, 1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t1, s_hr, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_take, NULL)));
    -- -> Возвращена: (TS=Отправлена and TR=Вернуть) or (TS=На проверке and TR=Вернуть)
    PERFORM ins_formula(t1, s_ret, 1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t1, s_ret, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_return, NULL)));
    PERFORM ins_formula(t1, s_ret, 2, 1, (SELECT o_id FROM ins_predicat(s_hr, NULL, NULL)));
    PERFORM ins_formula(t1, s_ret, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_return, NULL)));
    -- -> На утверждении: (TS=Отправлена or TS=На проверке) and TR=Сформировать приказ and PAR=1
    PERFORM ins_formula(t1, s_mng, 1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t1, s_mng, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_order, NULL)));
    PERFORM ins_formula(t1, s_mng, 1, 3, p_par);
    PERFORM ins_formula(t1, s_mng, 2, 1, (SELECT o_id FROM ins_predicat(s_hr, NULL, NULL)));
    PERFORM ins_formula(t1, s_mng, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_order, NULL)));
    PERFORM ins_formula(t1, s_mng, 2, 3, p_par);
    -- -> Утверждена / Отклонена
    PERFORM ins_formula(t1, s_appr, 1, 1, (SELECT o_id FROM ins_predicat(s_mng, NULL, NULL)));
    PERFORM ins_formula(t1, s_appr, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_approve, NULL)));
    PERFORM ins_formula(t1, s_rej,  1, 1, (SELECT o_id FROM ins_predicat(s_mng, NULL, NULL)));
    PERFORM ins_formula(t1, s_rej,  1, 2, (SELECT o_id FROM ins_predicat(NULL, d_reject, NULL)));
    -- -> Завершена: (TS=Утверждена or TS=Отклонена) and TR=Завершить
    PERFORM ins_formula(t1, s_done, 1, 1, (SELECT o_id FROM ins_predicat(s_appr, NULL, NULL)));
    PERFORM ins_formula(t1, s_done, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_complete, NULL)));
    PERFORM ins_formula(t1, s_done, 2, 1, (SELECT o_id FROM ins_predicat(s_rej, NULL, NULL)));
    PERFORM ins_formula(t1, s_done, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_complete, NULL)));

    -- ================================================================
    -- Шаблон 2. Регистрация документа о временной нетрудоспособности
    -- (для класса sick_leave: без приказа и утверждения руководителем)
    -- ================================================================
    SELECT o_id INTO t2 FROM ins_type_process('Регистрация листка нетрудоспособности', v_hr, 'sick_leave', 1, 1::SMALLINT,
        'Документ о нетрудоспособности -> проверка кадровым отделом -> принятие к учету');
    UPDATE type_process SET base_process = t1 WHERE id_type_pr = t2 AND base_process IS NULL;

    PERFORM ins_state(t2, s_draft, 1::SMALLINT, 0::SMALLINT);
    PERFORM ins_state(t2, s_sent);
    PERFORM ins_state(t2, s_hr);
    PERFORM ins_state(t2, s_ret);
    PERFORM ins_state(t2, s_done, 0::SMALLINT, 1::SMALLINT);

    PERFORM ins_state_decision(t2, s_draft, d_submit);
    PERFORM ins_state_decision(t2, s_ret,   d_submit);
    PERFORM ins_state_decision(t2, s_sent,  d_take);
    PERFORM ins_state_decision(t2, s_sent,  d_return);
    PERFORM ins_state_decision(t2, s_hr,    d_return);
    PERFORM ins_state_decision(t2, s_hr,    d_accept);

    PERFORM ins_access_state(t2, s_draft, g_emp); PERFORM ins_access_state(t2, s_draft, g_hr);
    PERFORM ins_access_state(t2, s_draft, g_mng);
    PERFORM ins_access_state(t2, s_ret,   g_emp); PERFORM ins_access_state(t2, s_ret,   g_hr);
    PERFORM ins_access_state(t2, s_ret,   g_mng);
    PERFORM ins_access_state(t2, s_sent,  g_hr);
    PERFORM ins_access_state(t2, s_hr,    g_hr);
    FOR st IN SELECT id_state FROM state WHERE id_type_pr = t2 LOOP
        PERFORM ins_access_state(t2, st, g_adm);
    END LOOP;

    PERFORM ins_formula(t2, s_sent, 1, 1, (SELECT o_id FROM ins_predicat(s_draft, NULL, NULL)));
    PERFORM ins_formula(t2, s_sent, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_submit, NULL)));
    PERFORM ins_formula(t2, s_sent, 1, 3, p_par);
    PERFORM ins_formula(t2, s_sent, 2, 1, (SELECT o_id FROM ins_predicat(s_ret, NULL, NULL)));
    PERFORM ins_formula(t2, s_sent, 2, 2, (SELECT o_id FROM ins_predicat(NULL, d_submit, NULL)));
    PERFORM ins_formula(t2, s_sent, 2, 3, p_par);
    PERFORM ins_formula(t2, s_hr,   1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t2, s_hr,   1, 2, (SELECT o_id FROM ins_predicat(NULL, d_take, NULL)));
    PERFORM ins_formula(t2, s_ret,  1, 1, (SELECT o_id FROM ins_predicat(s_sent, NULL, NULL)));
    PERFORM ins_formula(t2, s_ret,  1, 2, (SELECT o_id FROM ins_predicat(NULL, d_return, NULL)));
    PERFORM ins_formula(t2, s_ret,  2, 1, (SELECT o_id FROM ins_predicat(s_hr, NULL, NULL)));
    PERFORM ins_formula(t2, s_ret,  2, 2, (SELECT o_id FROM ins_predicat(NULL, d_return, NULL)));
    -- -> Завершена: TS=На проверке and TR=Принять к учету and PAR=1 (файл приложен)
    PERFORM ins_formula(t2, s_done, 1, 1, (SELECT o_id FROM ins_predicat(s_hr, NULL, NULL)));
    PERFORM ins_formula(t2, s_done, 1, 2, (SELECT o_id FROM ins_predicat(NULL, d_accept, NULL)));
    PERFORM ins_formula(t2, s_done, 1, 3, p_par);
END $$;

-- ---------- Перенос существующих заявок в исполнитель ----------
-- Для заявок, созданных до появления каркаса, создается экземпляр процесса
-- с одной позицией траектории в состоянии, совпадающем с текущим статусом.
DO $$
DECLARE r RECORD; v_tp INTEGER; v_state INTEGER; v_pr INTEGER;
BEGIN
    FOR r IN SELECT dr.* FROM document_requests dr
             WHERE NOT EXISTS (SELECT 1 FROM process p WHERE p.id_prod = dr.id) LOOP
        v_tp := find_type_process(r.document_type_id);
        SELECT s.id_state INTO v_state FROM state s JOIN type_state ts ON ts.id_state = s.id_state
        WHERE s.id_type_pr = v_tp AND ts.name = r.status;
        IF v_state IS NULL THEN
            -- статус отсутствует в шаблоне (например, приказ по больничному) — общий шаблон
            v_tp := find_type_process(NULL);
            SELECT s.id_state INTO v_state FROM state s JOIN type_state ts ON ts.id_state = s.id_state
            WHERE s.id_type_pr = v_tp AND ts.name = r.status;
        END IF;
        CONTINUE WHEN v_state IS NULL;
        INSERT INTO process (id_type_pr, id_prod, id_per, d_beg) VALUES (v_tp, r.id, r.created_by, r.created_at)
        RETURNING id_process INTO v_pr;
        INSERT INTO trajectory (id_process, num_pos, id_state, d_beg, comment)
        VALUES (v_pr, 1, v_state, r.updated_at, 'Перенесено из статуса заявки');
        IF EXISTS (SELECT 1 FROM state WHERE id_type_pr = v_tp AND id_state = v_state AND flag_end = 1) THEN
            UPDATE process SET d_end = r.updated_at WHERE id_process = v_pr;
        END IF;
    END LOOP;
END $$;
