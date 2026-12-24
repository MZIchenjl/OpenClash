(() => {
    'use strict';

    const urls = {
        login: '<%=url("admin", "services", "openclash", "efan_login")%>',
        refresh: '<%=url("admin", "services", "openclash", "efan_refresh")%>',
        status: '<%=url("admin", "services", "openclash", "efan_status")%>',
        logout: '<%=url("admin", "services", "openclash", "efan_logout")%>'
    };
    const field = id => document.getElementById('efan-' + id);
    const panel = field('panel');
    const email = field('email');
    const password = field('password');
    const reveal = field('show-password');
    const login = field('login-button');
    const refresh = field('refresh-button');
    const logout = field('logout-button');
    const retry = field('retry');
    const state = field('account-state');
    const message = field('message');
    let account = '';
    let pending = false;

    const errors = {
        busy: '<%:Another Efan update is running. Try again shortly.%>',
        invalid_api_host: '<%:Efan API address is invalid%>',
        invalid_email: '<%:Email address is invalid%>',
        invalid_password: '<%:Password is required%>',
        invalid_service: '<%:Service information is invalid%>',
        storage_error: '<%:Cannot save the router cache%>',
        mihomo_missing: '<%:The x365-capable Mihomo core is not installed%>',
        mihomo_validation_failed: '<%:The generated Mihomo configuration did not pass validation%>',
        invalid_cache: '<%:The account cache is invalid%>',
        invalid_header: '<%:The request header is invalid%>',
        response_too_large: '<%:The server response is too large%>',
        network_error: '<%:Cannot connect to the Efan service%>',
        invalid_response: '<%:The server response is invalid%>',
        invalid_config: '<%:The service configuration is invalid%>',
        decrypt_failed: '<%:Cannot decrypt the service configuration%>',
        invalid_node: '<%:The x365 node is invalid%>',
        login_failed: '<%:Login failed; check the account and password%>',
        client_missing: '<%:The Efan client is not installed%>',
        spawn_failed: '<%:Cannot start the Efan client%>',
        invalid_client_response: '<%:The Efan client returned an invalid response%>',
        internal_error: '<%:Internal processing error%>',
        luci_session: '<%:LuCI session expired; reload this page and sign in again.%>',
        luci_network: '<%:Cannot reach the LuCI Efan endpoint%>',
        luci_response: '<%:LuCI returned an invalid response%>'
    };
    const serviceStates = {
        active: '<%:Active%>', pending: '<%:Pending%>', suspended: '<%:Suspended%>',
        cancelled: '<%:Cancelled%>', canceled: '<%:Cancelled%>', terminated: '<%:Terminated%>', expired: '<%:Expired%>'
    };
    const fetchStates = {
        updated: '<%:Updated%>', cached: '<%:Cached%>', ready: '<%:Ready%>',
        not_fetched: '<%:Not fetched%>', error: '<%:Failed%>', auth_invalid: '<%:Token expired%>'
    };

    function errorText(code) {
        if (/^http_\d{3}$/.test(code)) return '<%:Efan service returned an HTTP error%> ' + code.slice(5);
        return errors[code] || '<%:Efan operation failed%>';
    }

    function notify(text, type = 'error') {
        message.textContent = text;
        message.dataset.type = type;
    }

    function showPassword(visible) {
        password.type = visible ? 'text' : 'password';
        reveal.querySelector('use').setAttribute('href', visible ? '#oc-icon-eye-off' : '#oc-icon-eye');
        reveal.setAttribute('aria-label', visible ? '<%:Hide Password%>' : '<%:Show Password%>');
    }

    function showSession(status, address = '') {
        account = status === 'logged_in' ? address : '';
        const labels = {
            logged_in: '<%:Logged in%>', logged_out: '<%:Not logged in%>',
            expired: '<%:Login expired%>', error: '<%:Status unavailable%>'
        };
        state.textContent = labels[status];
        state.dataset.state = status;
        field('account-email').textContent = account;
        field('account-email').hidden = !account;
        field('actions').hidden = !account;
        field('login').hidden = !!account || status === 'error';
        email.value = account ? '' : address;
        retry.hidden = status !== 'error';
    }

    const dateTime = new Intl.DateTimeFormat(undefined, {
        year: 'numeric', month: '2-digit', day: '2-digit',
        hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23'
    });

    function formatTime(value) {
        // The service API uses Unix seconds. Older caches only have an ISO due date.
        const date = new Date(typeof value === 'number' ? value * 1000 : value);
        return date.getTime() > 0 ? dateTime.format(date) : '—';
    }

    function formatTraffic(bytes) {
        if (!Number.isFinite(bytes) || bytes < 0) return '—';
        const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
        let index = 0;
        while (bytes >= 1024 && index < units.length - 1) {
            bytes /= 1024;
            index++;
        }
        return Number(bytes.toFixed(2)) + ' ' + units[index];
    }

    function append(parent, tag, text = '') {
        const el = document.createElement(tag);
        el.textContent = text;
        parent.appendChild(el);
        return el;
    }

    function addPlan(body, service) {
        const plan = service.plan || {};
        const row = body.insertRow();
        row.className = 'efan-plan-row';
        const cell = row.insertCell();
        cell.colSpan = 4;
        const details = append(cell, 'div');
        details.className = 'efan-plan';
        const dates = append(details, 'div');
        dates.className = 'efan-dates';
        append(dates, 'span', '<%:Service created%>');
        append(dates, 'span', formatTime(plan.created_at));
        append(dates, 'span', '<%:Expires%>');
        append(dates, 'span', formatTime(plan.expired_at ?? service.next_due_date));

        const traffic = append(details, 'div');
        traffic.className = 'efan-traffic';
        if (!service.plan) {
            append(traffic, 'small', '<%:Refresh all services to see traffic usage.%>');
            return;
        }
        const quota = append(traffic, 'div');
        const remaining = append(quota, 'span', '<%:Remaining traffic%> ');
        append(remaining, 'strong', formatTraffic(plan.remaining_bytes));
        append(quota, 'span', '<%:Total traffic%> ' + formatTraffic(plan.total_bytes));
        if (plan.total_bytes > 0 && Number.isFinite(plan.remaining_bytes)) {
            const bar = append(traffic, 'progress');
            bar.max = plan.total_bytes;
            bar.value = plan.remaining_bytes;
            bar.setAttribute('aria-label', '<%:Remaining traffic%>');
        }
        const summary = append(traffic, 'small');
        append(summary, 'span', '<%:Used this cycle%> ' + formatTraffic(plan.used_bytes));
        append(summary, 'span', '<%:Updated at%> ' + formatTime(plan.fetched_at));
    }

    function addRow(body, service) {
        const row = body.insertRow();
        const name = row.insertCell();
        name.textContent = service.name || '#' + service.id;
        if (service.id != null) {
            const label = String(service.account_status || '');
            append(name, 'small', ['#' + service.id, serviceStates[label.toLowerCase()] || label].filter(Boolean).join(' · '));
        }
        const count = row.insertCell();
        count.textContent = service.nodes == null ? '—' : service.nodes + ' <%:nodes%>';
        const status = row.insertCell();
        status.dataset.state = service.status;
        status.textContent = service.error ? errorText(service.error) : fetchStates[service.status] || '—';
        const file = row.insertCell();
        if (service.config && service.config_exists !== false) {
            file.textContent = service.config.split('/').pop();
            file.title = service.config;
        } else {
            file.textContent = '—';
        }
    }

    function renderServices(result) {
        const services = Array.isArray(result.services) ? result.services : [];
        const body = field('services').tBodies[0];
        body.replaceChildren();
        field('services-wrap').hidden = !services.length && !result.all_config_exists;
        const parts = [services.length + ' <%:services%>', (result.ready_count || 0) + ' <%:ready%>'];
        if (result.failed_count) parts.push(result.failed_count + ' <%:failed%>');
        field('account-summary').textContent = parts.join(' · ');
        services.forEach(service => {
            addRow(body, service);
            addPlan(body, service);
        });
        if (result.all_config_exists) {
            addRow(body, {
                name: '<%:Combined configuration%>', config: result.all_config,
                status: result.fetch_state === 'ready' ? 'ready' : 'cached'
            });
        }
    }

    function handleResult(result, action) {
        if (result.session_state === 'expired' || result.error === 'not_logged_in') {
            showSession('expired', result.email || account);
            renderServices(result);
            notify('<%:Your session expired. Sign in again to update the saved configurations.%>');
            return;
        }
        if (result.status !== 'ok') {
            if (action === 'status') showSession('error');
            notify(errorText(result.error));
            if (action === 'login') password.focus();
            return;
        }
        showSession(result.session_state, result.session_state === 'logged_in' ? result.email : '');
        renderServices(result);
        if (action === 'logout') {
            notify('<%:Signed out. Your configurations are still available.%>', 'success');
        } else if (result.fetch_state === 'partial') {
            notify('<%:Some services failed to update%>');
        } else if (result.fetch_state === 'failed') {
            notify('<%:No services updated. Check the status of each service below.%>');
        } else if (result.fetch_state === 'empty') {
            notify('<%:This account has no services.%>', 'info');
        } else if (action === 'refresh') {
            notify('<%:Every service configuration was refreshed.%>', 'success');
        }
    }

    async function request(action, data) {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 90000);
        try {
            const response = await fetch(urls[action], {
                method: 'POST', body: new URLSearchParams(data), signal: controller.signal,
                headers: { 'X-Requested-With': 'XMLHttpRequest' }
            });
            if (response.redirected || response.status === 401 || response.status === 403) {
                return { error: 'luci_session' };
            }
            const result = await response.json().catch(() => null);
            if (!response.ok || !result || !['ok', 'error'].includes(result.status)) {
                return { error: 'luci_response' };
            }
            if (result.status === 'error' || result.session_state === 'logged_out') return result;
            if (result.session_state !== 'logged_in' || !result.email || !Array.isArray(result.services)) {
                return { error: 'luci_response' };
            }
            return result;
        } catch {
            return { error: 'luci_network' };
        } finally {
            clearTimeout(timer);
        }
    }

    async function run(action, data = { email: account }) {
        if (pending) return;
        pending = true;
        const buttons = { login, refresh, logout, status: retry };
        const button = buttons[action];
        const progress = {
            login: '<%:Logging in...%>', refresh: '<%:Refreshing services...%>', logout: '<%:Logging out...%>'
        };
        const controls = [email, password, reveal, login, refresh, logout, retry];
        panel.setAttribute('aria-busy', 'true');
        controls.forEach(control => { control.disabled = true; });
        ocSetBtnBusy(button, true, progress[action]);
        notify('');
        const result = await request(action, data);
        ocSetBtnBusy(button, false);
        controls.forEach(control => { control.disabled = false; });
        panel.setAttribute('aria-busy', 'false');
        pending = false;
        handleResult(result, action);
    }

    function signIn() {
        if (pending) return;
        if (!email.value.trim() || !email.validity.valid) {
            notify(errors.invalid_email);
            email.focus();
            return;
        }
        if (!password.value) {
            notify(errors.invalid_password);
            password.focus();
            return;
        }
        const data = { email: email.value.trim(), password: password.value };
        password.value = '';
        showPassword(false);
        run('login', data);
    }

    field('login').addEventListener('keydown', event => {
        if (event.key !== 'Enter' || event.isComposing || event.target.tagName !== 'INPUT') return;
        event.preventDefault();
        if (event.target === email && !password.value) password.focus();
        else signIn();
    });
    reveal.addEventListener('click', () => showPassword(password.type === 'password'));
    login.addEventListener('click', signIn);
    retry.addEventListener('click', () => run('status'));
    refresh.addEventListener('click', () => run('refresh'));
    logout.addEventListener('click', async () => {
        const confirmed = await ocConfirm({
            title: '<%:Logout Account%>',
            body: '<%:Remove this account from the router? Saved configurations will remain available.%>',
            buttons: [
                { label: '<%:Cancel%>', value: false },
                { label: '<%:Logout Account%>', value: true, kind: 'danger' }
            ]
        });
        if (confirmed) run('logout');
    });
    run('status');
})();
