-- =====================================================================
-- 08. Тестирование взаимодействия процессов (задание 3-1-2).
-- Запуск (после alembic upgrade head и python -m app.db.seed):
--   docker exec -i vlk-oil-postgres psql -U vlk_oil -d vlk_oil_hr < sql/08_interaction_tests.sql
-- Сценарий выполняется в транзакции и откатывается (ROLLBACK в конце).
-- =====================================================================
\pset pager off
\set ON_ERROR_STOP on
\set ECHO queries
BEGIN;

SELECT u.id AS emp FROM users u WHERE u.email = 'employee@vlk-oil.ru' \gset
SELECT u.id AS hr  FROM users u WHERE u.email = 'hr@vlk-oil.ru' \gset
SELECT u.id AS mng FROM users u WHERE u.email = 'manager@vlk-oil.ru' \gset
SELECT id_role AS r_sost FROM role_pr WHERE name = 'Состав' \gset
SELECT id_role AS r_cur  FROM role_pr WHERE name = 'Виза_текущего_руководителя' \gset
SELECT id_role AS r_new  FROM role_pr WHERE name = 'Виза_нового_руководителя' \gset
SELECT id_type_pr AS t3 FROM type_process WHERE name = 'Сводный приказ' \gset
SELECT id_type_pr AS t4 FROM type_process WHERE name = 'Согласование перевода с визированием' \gset
SELECT id_dec AS d_submit   FROM type_decision WHERE code = 'submit' \gset
SELECT id_dec AS d_take     FROM type_decision WHERE code = 'take' \gset
SELECT id_dec AS d_order    FROM type_decision WHERE code = 'make_order' \gset
SELECT id_dec AS d_approve  FROM type_decision WHERE code = 'approve' \gset
SELECT id_dec AS d_complete FROM type_decision WHERE code = 'complete' \gset
SELECT id_dec AS d_include  FROM type_decision WHERE code = 'include' \gset
SELECT id_dec AS d_send     FROM type_decision WHERE code = 'send_to_approval' \gset
SELECT id_dec AS d_vok      FROM type_decision WHERE code = 'visa_ok' \gset
SELECT id_dec AS d_vno      FROM type_decision WHERE code = 'visa_no' \gset

\echo '=== 1. Конструктор: роли и операторы взаимодействия ==='
\echo '--- 1.1. Ролевая структура шаблонов (ROLE_PR)'
SELECT r.id_role, r.name, r.kind, o.name AS owner_template, c.name AS child_template,
       s.name AS assign_state, d.name AS assign_dec, r.min_cnt, r.max_cnt
FROM role_pr r JOIN type_process o ON o.id_type_pr = r.owner_type_pr
LEFT JOIN type_process c ON c.id_type_pr = r.child_type_pr
LEFT JOIN type_state s ON s.id_state = r.assign_state
LEFT JOIN type_decision d ON d.id_dec = r.assign_dec ORDER BY r.id_role;
\echo '--- 1.2. Повторное добавление роли: o_res = 0'
SELECT * FROM ins_role('Состав', 'MEMBER', :t3);
\echo '--- 1.3. Операторы взаимодействия при входе в состояние (STATE_ACTION)'
SELECT t.name AS template, s.name AS state, a.num_act, a.kind, r.name AS role, d.name AS decision
FROM state_action a JOIN type_process t ON t.id_type_pr = a.id_type_pr
JOIN type_state s ON s.id_state = a.id_state
LEFT JOIN role_pr r ON r.id_role = a.id_role LEFT JOIN type_decision d ON d.id_dec = a.id_dec
ORDER BY a.id_type_pr, a.id_state, a.num_act;
\echo '--- 1.4. Предикаты общего вида (аргумент — роль, квантор, оператор)'
SELECT id_pred, id_state, id_dec, yes_par, id_role, quant, op, predicat_text(id_pred) AS text
FROM predicat WHERE id_role IS NOT NULL ORDER BY id_pred;
\echo '--- 1.5. Переходы шаблона «Сводный приказ»'
SELECT * FROM read_transitions(:t3);
\echo '--- 1.6. Переходы шаблона «Согласование перевода с визированием» (сторожевые условия с ролями)'
SELECT groups, state_name, dec_name, guard, next_state_name FROM read_transitions(:t4) WHERE guard LIKE '%(%';
\echo '--- 1.7. Системное решение недоступно пользователям (TYPE_DECISION.IS_SYSTEM)'
SELECT id_dec, name, code, is_system FROM type_decision WHERE is_system = 1;

\echo '=== 2. Пример 1. Сводный приказ: назначение, синхронизация, асинхронные сигналы, слияние ==='
-- Заявки-участники: две корректные заявки на отпуск и одна — в черновике
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Черновик', u.id FROM users u, document_types dt
WHERE u.id = :emp AND dt.code = 'scheduled_vacation' RETURNING id AS ra \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:ra, 'start_date', '2027-03-01'), (:ra, 'end_date', '2027-03-14'), (:ra, 'days_count', '14');
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Черновик', u.id FROM users u, document_types dt
WHERE u.id = :emp AND dt.code = 'unpaid_vacation' RETURNING id AS rb \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:rb, 'start_date', '2027-04-01'), (:rb, 'end_date', '2027-04-02'), (:rb, 'days_count', '2'), (:rb, 'reason', 'Семейные обстоятельства');
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Черновик', u.id FROM users u, document_types dt
WHERE u.id = :emp AND dt.code = 'scheduled_vacation' RETURNING id AS rd \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:rd, 'start_date', '2027-05-04'), (:rd, 'end_date', '2027-05-08'), (:rd, 'days_count', '5');
SELECT o_id_process AS pa FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :ra)), :ra, :emp) \gset
SELECT o_id_process AS pb FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :rb)), :rb, :emp) \gset
SELECT o_id_process AS pd FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :rd)), :rd, :emp) \gset
SELECT o_res, o_state_name FROM make_decision(:pa, :d_submit, :emp);
SELECT o_res, o_state_name FROM make_decision(:pa, :d_take, :hr);
SELECT o_res, o_state_name FROM make_decision(:pb, :d_submit, :emp);

-- Сводный приказ (формирует кадровый отдел)
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Формирование состава', u.id FROM users u, document_types dt
WHERE u.id = :hr AND dt.code = 'summary_order' RETURNING id AS rs \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES (:rs, 'order_title', 'О предоставлении отпусков');
\echo '--- 2.1. Объявление процесса сводного приказа (шаблон выбран по классу summary_order)'
SELECT * FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :rs)), :rs, :hr);
SELECT id_process AS ps FROM process WHERE id_prod = :rs \gset
\echo '--- 2.2. Направить на утверждение пустой состав: ДляВсех требует непустой состав, o_res = 0'
SELECT * FROM make_decision(:ps, :d_send, :hr);
\echo '--- 2.3. Назначение заявки A в состав: o_res = 1, событие ASSIGN поставлено в очередь'
SELECT * FROM assign_member(:ps, :r_sost, :pa, :hr);
SELECT id_event, kind, id_process, id_src, d_done FROM process_event WHERE id_src = :ps;
\echo '--- 2.4. Синхронизация: до обработки события заявка A не включена, o_res = 0'
SELECT c.id_state, s.name FROM cur_position(:pa) c JOIN type_state s USING (id_state);
SELECT * FROM make_decision(:ps, :d_send, :hr);
\echo '--- 2.5. Обработка очереди событий: заявка A -> «Включена в сводный приказ»'
SELECT * FROM dispatch_events();
SELECT c.id_state, s.name FROM cur_position(:pa) c JOIN type_state s USING (id_state);
\echo '--- 2.6. Назначение B: 1; повторное назначение B: -4; заявка в черновике: -6'
SELECT * FROM assign_member(:ps, :r_sost, :pb, :hr);
SELECT * FROM assign_member(:ps, :r_sost, :pb, :hr);
SELECT * FROM assign_member(:ps, :r_sost, :pd, :hr);
SELECT * FROM dispatch_events();
\echo '--- 2.7. Системное решение «Включить» пользователю недоступно: o_res = -3'
SELECT o_res, o_state_name FROM make_decision(:pd, :d_submit, :emp);
SELECT * FROM make_decision(:pd, :d_include, :hr);
\echo '--- 2.8. Все заявки состава включены: «Направить на утверждение» -> o_res = 1'
SELECT * FROM make_decision(:ps, :d_send, :hr);
\echo '--- 2.9. Назначение вне состояния «Формирование состава»: o_res = -2'
SELECT * FROM assign_member(:ps, :r_sost, :pd, :hr);
\echo '--- 2.10. Руководитель утверждает: асинхронный сигнал «Утвердить» всем заявкам состава'
SELECT * FROM make_decision(:ps, :d_approve, :mng, 'Утверждаю');
SELECT id_event, kind, id_process, d_done FROM process_event WHERE id_src = :ps AND kind = 'SIGNAL';
SELECT * FROM dispatch_events();
SELECT direction, role_name, id_process, id_prod, state_name FROM read_links(:ps);
\echo '--- 2.11. Слияние: завершить сводный приказ до завершения заявок состава нельзя, o_res = 0'
SELECT * FROM make_decision(:ps, :d_complete, :hr);
\echo '--- 2.12. Кадры завершают заявки состава, затем сводный приказ: o_res = 1'
SELECT o_res, o_state_name FROM make_decision(:pa, :d_complete, :hr);
SELECT o_res, o_state_name FROM make_decision(:pb, :d_complete, :hr);
SELECT * FROM make_decision(:ps, :d_complete, :hr);
\echo '--- 2.13. Траектории: сводный приказ и заявка A (решения от событий)'
SELECT num_pos, state_name, dec_name, person, comment FROM read_trajectory(:ps);
SELECT num_pos, state_name, dec_name, person, comment FROM read_trajectory(:pa);
\echo '--- 2.14. Журнал событий сводного приказа'
SELECT id_event, kind, id_src, id_process, dec_name, o_res, o_msg FROM read_events(:ps);

\echo '=== 3. Пример 2. Перевод с визированием: разветвление и слияние ==='
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Черновик', u.id FROM users u, document_types dt
WHERE u.id = :emp AND dt.code = 'transfer' RETURNING id AS rt \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:rt, 'current_position', 'Инженер по добыче'), (:rt, 'current_department', 'Производственный отдел'),
    (:rt, 'new_position', 'Инженер-технолог'), (:rt, 'new_department', 'Технологический отдел'),
    (:rt, 'transfer_date', '2027-02-01');
\echo '--- 3.1. Шаблон для класса transfer — «Согласование перевода с визированием»'
SELECT * FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :rt)), :rt, :emp);
SELECT p.id_process AS pt FROM process p WHERE p.id_prod = :rt \gset
SELECT t.name FROM process p JOIN type_process t USING (id_type_pr) WHERE p.id_process = :pt;
SELECT o_res, o_state_name FROM make_decision(:pt, :d_submit, :emp);
\echo '--- 3.2. Разветвление: при взятии на проверку порождаются два подпроцесса виз'
SELECT * FROM make_decision(:pt, :d_take, :hr);
SELECT direction, role_name, role_kind, id_process, template_name, state_name FROM read_links(:pt);
SELECT id_member AS c1 FROM proc_link WHERE id_owner = :pt AND id_role = :r_cur AND d_unlink IS NULL \gset
SELECT id_member AS c2 FROM proc_link WHERE id_owner = :pt AND id_role = :r_new AND d_unlink IS NULL \gset
\echo '--- 3.3. Слияние: приказ до получения виз сформировать нельзя, o_res = 0'
SELECT * FROM make_decision(:pt, :d_order, :hr);
\echo '--- 3.4. Решения по визе: руководителю доступны, кадрам — нет доступа (-2)'
SELECT 'manager' AS who, * FROM available_decisions(:c1, :mng);
SELECT * FROM make_decision(:c1, :d_vok, :hr);
\echo '--- 3.5. Первая виза получена — слияние еще не выполнено, o_res = 0'
SELECT * FROM make_decision(:c1, :d_vok, :mng);
SELECT * FROM make_decision(:pt, :d_order, :hr);
\echo '--- 3.6. Вторая виза получена — «Сформировать приказ» выполняется'
SELECT * FROM make_decision(:c2, :d_vok, :mng);
SELECT * FROM make_decision(:pt, :d_order, :hr);
SELECT num_pos, state_name, dec_name, person FROM read_trajectory(:pt);

\echo '--- 3.7. Отказ в визе: асинхронный сигнал владельцу «Вернуть на доработку»'
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT dt.id, u.employee_id, 'Черновик', u.id FROM users u, document_types dt
WHERE u.id = :emp AND dt.code = 'transfer' RETURNING id AS rt2 \gset
INSERT INTO request_fields (request_id, field_name, field_value)
SELECT :rt2, field_name, field_value FROM request_fields WHERE request_id = :rt;
SELECT o_id_process AS pt2 FROM ins_process(find_type_process((SELECT document_type_id FROM document_requests WHERE id = :rt2)), :rt2, :emp) \gset
SELECT o_res, o_state_name FROM make_decision(:pt2, :d_submit, :emp);
SELECT o_res, o_state_name FROM make_decision(:pt2, :d_take, :hr);
SELECT id_member AS c3 FROM proc_link WHERE id_owner = :pt2 AND id_role = :r_new AND d_unlink IS NULL \gset
SELECT * FROM make_decision(:c3, :d_vno, :mng, 'В подразделении нет вакансии');
SELECT id_event, kind, id_src, id_process, d_done FROM process_event WHERE id_src = :c3;
SELECT * FROM dispatch_events();
SELECT c.id_state, s.name FROM cur_position(:pt2) c JOIN type_state s USING (id_state);
\echo '--- 3.8. Повторная отправка и проверка: прежние подпроцессы отменены, порождены новые'
SELECT o_res, o_state_name FROM make_decision(:pt2, :d_submit, :emp);
SELECT o_res, o_state_name FROM make_decision(:pt2, :d_take, :hr);
SELECT l.id_link, r.name AS role_name, l.id_member, s.name AS state_name, l.d_unlink IS NOT NULL AS closed,
       p.d_end IS NOT NULL AS process_ended
FROM proc_link l JOIN role_pr r USING (id_role) JOIN process p ON p.id_process = l.id_member
CROSS JOIN LATERAL cur_position(l.id_member) c JOIN type_state s ON s.id_state = c.id_state
WHERE l.id_owner = :pt2 ORDER BY l.id_link;
SELECT num_pos, state_name, dec_name, person, comment FROM read_trajectory(:pt2);

ROLLBACK;
