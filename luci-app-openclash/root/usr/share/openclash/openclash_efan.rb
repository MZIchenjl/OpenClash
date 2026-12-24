#!/usr/bin/env ruby
# frozen_string_literal: true

require "base64"
require "json"
require "openssl"
require "uri"
require "yaml"
require "zlib"

# LuCI and curl exchange credentials over stdin. The router keeps service tokens
# for refreshes, while the password is used only for the login request.
module OpenClashEfan
  API_BASE = ENV.fetch("OPENCLASH_EFAN_API_BASE", "https://api.efanapp.com")
  ROOT = ENV.fetch("OPENCLASH_EFAN_ROOT", "/etc/openclash")
  CONFIG_DIR = File.join(ROOT, "config")
  CURL_BIN = ENV.fetch("OPENCLASH_EFAN_CURL", "curl")
  MAX_RESPONSE_BYTES = 16 * 1024 * 1024
  PRIVATE_KEY_MASK = "encoding".b
  PRIVATE_KEY_BLOB = Base64.decode64(<<~B64).freeze
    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
    RCspIU4xPCVJPjUsOCI7IUklIjxDTkJJRA==
  B64

  class Error < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  HttpResult = Struct.new(:status, :body, :curl_exit)

  module_function

  def now
    Time.now.to_i
  end

  def api_base
    uri = URI.parse(API_BASE)
    allowed = uri.scheme == "https" || (uri.scheme == "http" && ENV["OPENCLASH_EFAN_ALLOW_HTTP"] == "1")
    raise Error.new("invalid_api_host", "Efan API must use HTTPS") unless allowed && uri.host

    uri
  rescue URI::InvalidURIError
    raise Error.new("invalid_api_host", "Efan API host is invalid")
  end

  def mihomo_bin
    ENV.fetch("OPENCLASH_EFAN_MIHOMO", "/etc/openclash/core/clash_meta")
  end

  def sanitize_user(email)
    value = email.to_s.strip.downcase
    raise Error.new("invalid_email", "email is required") if value.empty? || value.bytesize > 254
    raise Error.new("invalid_email", "email format is invalid") unless value.match?(/\A[^\s@]+@[^\s@]+\z/)

    component = value.gsub(/[^a-z0-9@._+\-]/, "_")[0, 180]
    raise Error.new("invalid_email", "email cannot be used as a cache name") if component.empty?

    component
  end

  def sanitize_service_id(id)
    component = id.to_s.gsub(/[^A-Za-z0-9._+\-]/, "_")[0, 96]
    raise Error.new("invalid_service", "service id is missing") if component.empty?

    component
  end

  def account_path(email)
    File.join(ROOT, "efan-#{sanitize_user(email)}.json")
  end

  def config_path(email, service_id)
    File.join(CONFIG_DIR, "efan-#{sanitize_user(email)}-#{sanitize_service_id(service_id)}.yaml")
  end

  def all_config_path(email)
    config_path(email, "all")
  end

  def ensure_directories
    Dir.mkdir(ROOT, 0o700) unless Dir.exist?(ROOT)
    File.chmod(0o700, ROOT)
    Dir.mkdir(CONFIG_DIR, 0o700) unless Dir.exist?(CONFIG_DIR)
  rescue SystemCallError => e
    raise Error.new("storage_error", "cannot prepare OpenClash directories: #{e.message}")
  end

  def atomic_write(path, content, mode = 0o600)
    ensure_directories
    temp = "#{path}.tmp.#{$$}.#{rand(1_000_000)}"
    flags = File::WRONLY | File::CREAT | File::EXCL
    File.open(temp, flags, mode) do |file|
      file.write(content)
      file.flush
      file.fsync
    end
    yield temp if block_given?
    File.rename(temp, path)
  rescue SystemCallError => e
    raise Error.new("storage_error", "cannot update #{File.basename(path)}: #{e.message}")
  ensure
    File.delete(temp) if temp && File.exist?(temp)
  end

  def write_config(path, yaml)
    binary = mihomo_bin
    unless File.file?(binary) && File.executable?(binary)
      raise Error.new("mihomo_missing", "the x365-capable Mihomo core is not installed")
    end

    # Validate the exact file that will be renamed into place.
    atomic_write(path, yaml) do |temp|
      unless system(binary, "-t", "-f", temp, out: File::NULL, err: File::NULL)
        raise Error.new("mihomo_validation_failed", "the generated Mihomo configuration is invalid")
      end
    end
  end

  def read_json(path)
    JSON.parse(path == "-" ? $stdin.read : File.binread(path))
  rescue Errno::ENOENT
    raise Error.new("not_logged_in", "account cache does not exist")
  rescue JSON::ParserError
    raise Error.new("invalid_cache", "account cache is invalid")
  end

  def http_request(method, path, body: nil, token: nil)
    base = api_base
    url = URI.join(base.to_s.delete_suffix("/") + "/", path.delete_prefix("/"))
    if token&.match?(/[\r\n]/)
      raise Error.new("invalid_header", "header contains a line break")
    end

    # curl reads quoted options from stdin. JSON quoting also escapes embedded
    # quotes and backslashes in the login body for curl's config parser.
    options = ['header = "Accept: application/json"']
    options << "header = #{JSON.generate("Authorization: #{token}")}" if token
    if body
      options << 'header = "Content-Type: application/json"'
      options << "data-raw = #{JSON.generate(body)}"
    end
    args = [CURL_BIN, "-q", "--silent", "--config", "-", "--request", method,
            "--connect-timeout", "10", "--max-time", "30", "--max-filesize", MAX_RESPONSE_BYTES.to_s,
            "--write-out", "\n%{http_code}", url.to_s]
    output = IO.popen(args, "r+", err: File::NULL) do |curl|
      curl.puts(options)
      curl.close_write
      curl.read(MAX_RESPONSE_BYTES + 5).to_s
    end
    exit_code = $?.exitstatus
    response, _, status = output.rpartition("\n")
    if exit_code == 63 || output.bytesize > MAX_RESPONSE_BYTES + 4
      raise Error.new("response_too_large", "Efan API response is too large")
    end
    HttpResult.new(status.to_i, response, exit_code)
  rescue SystemCallError, IOError
    raise Error.new("network_error", "Efan API request failed")
  end

  def parse_json_response(result)
    raise Error.new("network_error", "Efan API request failed") unless result.curl_exit == 0
    raise Error.new("http_#{result.status}", "Efan API returned HTTP #{result.status}") unless result.status.between?(200, 299)

    response = JSON.parse(result.body)
    raise Error.new("invalid_response", "Efan API returned an invalid object") unless response.is_a?(Hash)

    response
  rescue JSON::ParserError
    raise Error.new("invalid_response", "Efan API returned invalid JSON")
  end

  def normalize_services(data)
    services = data["my_services"]
    raise Error.new("invalid_response", "login response has no my_services array") unless services.is_a?(Array)

    seen = {}
    services.map do |service|
      raise Error.new("invalid_response", "my_services contains a non-object item") unless service.is_a?(Hash)

      id = service["id"]
      token = service["access_token"]
      raise Error.new("invalid_response", "service id is missing") if id.nil? || id.to_s.empty?
      raise Error.new("invalid_response", "service access_token is missing") unless token.is_a?(String) && !token.empty?
      raise Error.new("invalid_response", "duplicate service id") if seen[id.to_s]
      raise Error.new("invalid_response", "service access_token contains a line break") if token.include?("\r") || token.include?("\n")

      seen[id.to_s] = true
      {
        "id" => id,
        "domain" => service["domain"],
        "status" => service["status"],
        "service_name" => service["service_name"],
        "next_due_date" => service["next_due_date"],
        "access_token" => token
      }
    end
  end

  def private_key
    @private_key ||= begin
      pem = PRIVATE_KEY_BLOB.bytes.each_with_index.map do |byte, index|
        byte ^ PRIVATE_KEY_MASK.getbyte(index % PRIVATE_KEY_MASK.bytesize)
      end.pack("C*")
      OpenSSL::PKey::RSA.new(pem)
    end
  end

  # Mirrors protocolabs-comm/comm.DecryptConfigData from efanapp 1.0.40:
  # base64 -> 256-byte RSA PKCS#1 v1.5 blocks -> zlib stream.
  def decrypt_proxy(encoded)
    raise Error.new("invalid_config", "proxy must be a Base64 string") unless encoded.is_a?(String) && !encoded.empty?

    ciphertext = Base64.strict_decode64(encoded)
    block_size = private_key.n.num_bytes
    unless block_size == 256 && !ciphertext.empty? && (ciphertext.bytesize % block_size).zero?
      raise Error.new("invalid_config", "proxy ciphertext has an invalid length")
    end
    compressed = ciphertext.bytes.each_slice(block_size).map do |chunk|
      private_key.private_decrypt(chunk.pack("C*"), OpenSSL::PKey::RSA::PKCS1_PADDING)
    end.join
    Zlib::Inflate.inflate(compressed)
  rescue ArgumentError, OpenSSL::PKey::RSAError, Zlib::Error => e
    raise Error.new("decrypt_failed", "cannot decrypt Efan proxy data: #{e.class}")
  end

  def safe_yaml_load(text)
    YAML.safe_load(text)
  rescue Psych::Exception => e
    raise Error.new("invalid_config", "decrypted proxy YAML is invalid: #{e.class}")
  end

  def query_values(uri)
    pairs = URI.decode_www_form(uri.query.to_s)
    grouped = pairs.group_by(&:first)
    allowed = %w[path host sni pbk sid]
    unknown = grouped.keys - allowed
    raise Error.new("invalid_node", "x365 URI contains unsupported query fields") unless unknown.empty?
    grouped.each_with_object({}) do |(key, values), output|
      raise Error.new("invalid_node", "x365 URI contains duplicate #{key}") unless values.length == 1
      output[key] = values.first[1]
    end
  end

  def parse_x365(name, raw_uri, udp: true)
    uri = URI.parse(raw_uri.to_s)
    raise Error.new("invalid_node", "node #{name} is not x365") unless uri.scheme == "x365"
    raise Error.new("invalid_node", "node #{name} has no server") if uri.hostname.to_s.empty?
    raise Error.new("invalid_node", "node #{name} has an invalid port") unless uri.port && uri.port.between?(1, 65_535)

    uuid = URI::DEFAULT_PARSER.unescape(uri.user.to_s)
    unless uuid.match?(/\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/)
      raise Error.new("invalid_node", "node #{name} has an invalid UUID")
    end
    query = query_values(uri)
    %w[path host sni pbk sid].each do |key|
      raise Error.new("invalid_node", "node #{name} is missing #{key}") if query[key].to_s.empty?
    end
    raise Error.new("invalid_node", "node #{name} has an invalid public key") unless query["pbk"].match?(/\A[A-Za-z0-9_-]{43}\z/)
    raise Error.new("invalid_node", "node #{name} has an invalid short id") unless query["sid"].match?(/\A(?:[0-9a-fA-F]{2}){1,8}\z/)

    {
      "name" => name.to_s,
      "type" => "x365",
      "server" => uri.hostname,
      "port" => uri.port,
      "uuid" => uuid.downcase,
      "host" => query["host"],
      "path" => query["path"],
      "sni" => query["sni"],
      "transport" => "h2",
      "client-fingerprint" => "chrome",
      "reality-opts" => {
        "public-key" => query["pbk"],
        "short-id" => query["sid"].downcase
      },
      "udp" => udp
    }
  rescue URI::InvalidURIError
    raise Error.new("invalid_node", "node #{name} has an invalid x365 URI")
  end

  def domain_rules(values, policy)
    Array(values).each_with_object([]) do |raw, rules|
      domain = raw.to_s.strip.sub(/\A\+\./, "")
      next if domain.empty? || domain.include?(",")
      rules << "DOMAIN-SUFFIX,#{domain},#{policy}"
    end
  end

  def mihomo_nameservers(values)
    supported = %w[udp tcp tls http https quic system ts tailscale dhcp rcode]
    Array(values).map(&:to_s).map(&:strip).reject(&:empty?).select do |server|
      scheme = server[/\A([A-Za-z][A-Za-z0-9+.-]*):\/\//, 1]
      scheme.nil? || supported.include?(scheme.downcase)
    end
  end

  def convert_config(app_data, service, udp: true)
    unless app_data.is_a?(Hash) && app_data["proxy"].is_a?(String) && app_data["servers"].is_a?(Array) && app_data["user"].is_a?(Hash)
      raise Error.new("invalid_config", "app response must contain proxy, servers, and user")
    end

    source = safe_yaml_load(decrypt_proxy(app_data["proxy"]))
    unless source.is_a?(Hash) && source["proxies"].is_a?(Hash)
      raise Error.new("invalid_config", "decrypted YAML has no proxies map")
    end

    metadata = app_data["servers"].select { |item| item.is_a?(Hash) && item["name"].is_a?(String) }
    metadata_by_name = metadata.each_with_object({}) { |item, memo| memo[item["name"]] = item }
    ordered_names = source["proxies"].keys.select do |name|
      item = metadata_by_name[name]
      item.nil? || item["show"].to_i != 0
    end.sort_by do |name|
      item = metadata_by_name[name]
      item ? [item["sort_order"].to_i, item["id"].to_i, name.to_s] : [2**31, 2**31, name.to_s]
    end

    proxies = []
    ordered_names.each do |name|
      values = Array(source["proxies"][name])
      values.each_with_index do |raw_uri, index|
        node_name = values.length == 1 ? name.to_s : "#{name} ##{index + 1}"
        proxies << parse_x365(node_name, raw_uri, udp: udp)
      end
    end
    raise Error.new("invalid_config", "no visible x365 nodes were found") if proxies.empty?

    names = proxies.map { |proxy| proxy["name"] }
    service_name = service["service_name"].to_s.gsub(/[\r\n]/, " ").strip[0, 80]
    service_name = "Efan service #{service['id']}" if service_name.empty?
    group_name = "Efan - #{service_name}"
    auto_group_name = "#{group_name} Auto"
    output = {
      "mixed-port" => (source["port"].to_i.between?(1, 65_535) ? source["port"].to_i : 7890),
      "allow-lan" => true,
      "mode" => "rule",
      "log-level" => "info",
      "proxies" => proxies,
      "proxy-groups" => [
        {"name" => group_name, "type" => "select", "proxies" => [auto_group_name] + names},
        {"name" => auto_group_name, "type" => "url-test", "url" => "https://www.gstatic.com/generate_204", "interval" => 300, "proxies" => names}
      ],
      "rules" => ["DOMAIN,#{api_base.host},DIRECT"] + domain_rules(source["direct_domain"], "DIRECT") +
        domain_rules(source["proxy_domain"], group_name) + ["MATCH,#{group_name}"]
    }

    nameservers = mihomo_nameservers(source["domain_resolver"])
    defaults = mihomo_nameservers(source["local_dns"])
    unless nameservers.empty?
      output["dns"] = {"enable" => true, "nameserver" => nameservers}
      output["dns"]["default-nameserver"] = defaults unless defaults.empty?
    end
    "# Generated from Efan service #{service_name}\n" + YAML.dump(output)
  end

  # OpenClash activates one Mihomo configuration at a time. Keep the required
  # per-service files, and also build an account-wide file so every service can
  # be selected without switching the active configuration.
  def build_all_config(email, services)
    proxies = []
    used_names = {}
    service_groups = []
    service_choices = []
    nameservers = []
    default_nameservers = []

    services.each do |service|
      path = config_path(email, service["id"])
      next unless File.file?(path)

      source = safe_yaml_load(File.binread(path))
      next unless source.is_a?(Hash) && source["proxies"].is_a?(Array) && !source["proxies"].empty?

      service_name = service["service_name"].to_s.gsub(/[\r\n]/, " ").strip[0, 80]
      service_name = "Efan service" if service_name.empty?
      group_name = "Efan - #{service_name} (#{sanitize_service_id(service['id'])})"
      auto_group_name = "#{group_name} Auto"
      node_names = []
      source["proxies"].each do |raw_proxy|
        next unless raw_proxy.is_a?(Hash) && !raw_proxy["name"].to_s.empty?

        proxy = raw_proxy.dup
        proxy["name"] = "#{service_name} / #{raw_proxy['name']}"
        suffix = 2
        candidate = proxy["name"]
        while used_names.key?(candidate)
          candidate = "#{proxy['name']} ##{suffix}"
          suffix += 1
        end
        used_names[candidate] = true
        proxy["name"] = candidate
        proxies << proxy
        node_names << candidate
      end
      next if node_names.empty?

      service_choices << group_name
      service_groups << {"name" => group_name, "type" => "select", "proxies" => [auto_group_name] + node_names}
      service_groups << {
        "name" => auto_group_name,
        "type" => "url-test",
        "url" => "https://www.gstatic.com/generate_204",
        "interval" => 300,
        "proxies" => node_names
      }
      dns = source["dns"]
      if dns.is_a?(Hash)
        nameservers.concat(Array(dns["nameserver"]))
        default_nameservers.concat(Array(dns["default-nameserver"]))
      end
    end
    return nil if service_choices.empty?

    output = {
      "mixed-port" => 7890,
      "allow-lan" => true,
      "mode" => "rule",
      "log-level" => "info",
      "proxies" => proxies,
      "proxy-groups" => [
        {"name" => "Efan Services", "type" => "select", "proxies" => service_choices}
      ] + service_groups,
      "rules" => ["DOMAIN,#{api_base.host},DIRECT", "MATCH,Efan Services"]
    }
    nameservers = nameservers.compact.map(&:to_s).reject(&:empty?).uniq
    default_nameservers = default_nameservers.compact.map(&:to_s).reject(&:empty?).uniq
    unless nameservers.empty?
      output["dns"] = {"enable" => true, "nameserver" => nameservers}
      output["dns"]["default-nameserver"] = default_nameservers unless default_nameservers.empty?
    end
    "# Generated from every cached Efan service\n" + YAML.dump(output)
  end

  def update_all_config(email, services)
    yaml = build_all_config(email, services)
    return nil unless yaml

    path = all_config_path(email)
    write_config(path, yaml)
    path
  end

  def plan_snapshot(user)
    # The service user also contains credentials. Keep only numeric plan data.
    fields = user.slice("created_at", "expired_at", "transfer_enable", "u", "d").select do |_, value|
      value.is_a?(Integer) && value >= 0
    end
    total, upload, download = fields.values_at("transfer_enable", "u", "d")
    used = upload + download if upload && download
    remaining = [total - used, 0].max if total && used
    {
      "created_at" => fields["created_at"],
      "expired_at" => fields["expired_at"],
      "total_bytes" => total,
      "used_bytes" => used,
      "remaining_bytes" => remaining,
      "fetched_at" => now
    }.compact
  end

  def service_info(email, service)
    path = config_path(email, service["id"])
    exists = File.file?(path)
    plan = service["plan"]
    if plan.is_a?(Hash)
      public_plan = plan.slice("created_at", "expired_at", "total_bytes", "used_bytes", "remaining_bytes", "fetched_at")
    end
    {
      "id" => service["id"],
      "name" => service["service_name"],
      "account_status" => service["status"],
      "next_due_date" => service["next_due_date"],
      "plan" => public_plan,
      "nodes" => exists ? service["last_node_count"] : nil,
      "config" => path,
      "config_exists" => exists
    }
  end

  def fetch_service(email, service, udp: true)
    result = http_request("GET", "/v1/app?flag=wassvpn", token: service.fetch("access_token"))
    if result.curl_exit == 0 && [401, 403].include?(result.status)
      return service_info(email, service).merge("status" => "auth_invalid", "http_status" => result.status)
    end

    data = parse_json_response(result)
    yaml = convert_config(data, service, udp: udp)
    write_config(config_path(email, service["id"]), yaml)
    service["plan"] = plan_snapshot(data.fetch("user"))
    service_info(email, service).merge(
      "status" => "updated",
      "nodes" => safe_yaml_load(yaml)["proxies"].length,
      "updated_at" => service["plan"]["fetched_at"]
    )
  rescue Error => e
    service_info(email, service).merge("status" => "error", "error" => e.code, "message" => e.message)
  end

  def refresh_cache(cache, udp: true)
    email = cache["email"]
    services = cache["services"]
    raise Error.new("invalid_cache", "account cache has no services") unless services.is_a?(Array)

    results = services.map { |service| fetch_service(email, service, udp: udp) }
    if results.any? { |item| item["status"] == "auth_invalid" }
      File.delete(account_path(email)) if File.exist?(account_path(email))
    else
      services.zip(results) do |service, item|
        service["last_fetch_status"] = item["status"]
        service["last_error"] = item["error"]
        service["last_fetched_at"] = item["updated_at"] if item["updated_at"]
        service["last_node_count"] = item["nodes"] if item["nodes"]
      end
      cache["updated_at"] = now
      atomic_write(account_path(email), JSON.pretty_generate(cache) + "\n", 0o600)
    end
    update_all_config(email, services) if results.any? { |item| item["status"] == "updated" }
    results
  end

  def login(input_path, udp: true)
    request = read_json(input_path)
    with_cache_lock { login_request(request, udp: udp) }
  ensure
    File.delete(input_path) if input_path && input_path != "-" && File.file?(input_path)
  end

  def login_request(request, udp: true)
    email = request["email"].to_s.strip.downcase
    password = request["password"]
    sanitize_user(email)
    raise Error.new("invalid_password", "password is required") unless password.is_a?(String) && !password.empty?

    result = http_request("POST", "/v1/login", body: JSON.generate("email" => email, "password" => password))
    response = parse_json_response(result)
    unless response["code"].to_s == "0" && response["data"].is_a?(Hash)
      raise Error.new("login_failed", "login failed")
    end
    services = normalize_services(response["data"])
    cache = {"schema" => 1, "email" => email, "services" => services}
    results = refresh_cache(cache, udp: udp)
    operation_result(email, results)
  end

  def refresh(email, udp: true)
    cache = read_json(account_path(email))
    results = refresh_cache(cache, udp: udp)
    operation_result(cache["email"], results)
  end

  def account_cache_paths
    Dir.glob(File.join(ROOT, "efan-*.json")).select { |path| File.file?(path) }.sort
  end

  # Used by cron. The aggregate intentionally contains no account
  # identifiers or service tokens because it may be written to system logs.
  def refresh_all(udp: true)
    paths = account_cache_paths
    totals = {
      "account_count" => paths.length,
      "processed_account_count" => 0,
      "failed_account_count" => 0,
      "service_count" => 0,
      "ready_count" => 0,
      "failed_count" => 0,
      "auth_invalid_count" => 0
    }

    paths.each do |path|
      account_service_count = 0
      begin
        cache = read_json(path)
        email = cache["email"].to_s.strip.downcase
        expected_path = account_path(email)
        raise Error.new("invalid_cache", "account cache filename does not match its email") unless expected_path == path
        raise Error.new("invalid_cache", "account cache has no services") unless cache["services"].is_a?(Array)

        account_service_count = cache["services"].length
        totals["service_count"] += account_service_count
        summary = fetch_summary(refresh_cache(cache, udp: udp))
        totals["ready_count"] += summary["ready_count"]
        totals["failed_count"] += summary["failed_count"]
        totals["auth_invalid_count"] += summary["auth_invalid_count"]
        totals["processed_account_count"] += 1
      rescue Error, SystemCallError, JSON::ParserError
        totals["failed_count"] += account_service_count
        totals["failed_account_count"] += 1
      end
    end

    remaining = account_cache_paths.length
    output = {
      "status" => (totals["failed_account_count"].zero? && totals["failed_count"].zero? && totals["auth_invalid_count"].zero?) ? "ok" : "error",
      "session_state" => paths.empty? ? "logged_out" : (remaining.zero? ? "expired" : "logged_in"),
      "remaining_account_count" => remaining
    }.merge(totals)
    if totals["auth_invalid_count"].positive?
      output["error"] = "service_auth_invalid"
    elsif totals["failed_account_count"].positive? || totals["failed_count"].positive?
      output["error"] = "refresh_failed"
    end
    output
  end

  def logout(email)
    path = account_path(email)
    existed = File.exist?(path)
    File.delete(path) if existed
    {
      "status" => "ok",
      "session_state" => "logged_out",
      "email" => email.to_s.strip.downcase,
      "account_cache_deleted" => existed,
      "configs_preserved" => true
    }
  end

  def status(email)
    return discovered_status if email.to_s.strip.empty?

    cache = read_json(account_path(email))
    raise Error.new("invalid_cache", "account cache has no services") unless cache["services"].is_a?(Array)

    services = cache["services"].map do |service|
      info = service_info(cache["email"], service)
      state = service["last_fetch_status"] || "cached"
      state = "not_fetched" if !info["config_exists"] && state != "error"
      info.merge(
        "status" => state,
        "error" => service["last_error"],
        "last_fetch_status" => service["last_fetch_status"],
        "last_fetched_at" => service["last_fetched_at"]
      )
    end
    {
      "status" => "ok",
      "session_state" => "logged_in",
      "email" => cache["email"],
      "updated_at" => cache["updated_at"],
      "remembered_on_router" => true,
      "all_config" => all_config_path(cache["email"]),
      "all_config_exists" => File.file?(all_config_path(cache["email"])),
      "services" => services
    }.merge(fetch_summary(services))
  end

  def fetch_summary(results)
    total = results.length
    ready = results.count { |item| %w[updated cached ready].include?(item["status"]) }
    auth_invalid = results.count { |item| item["status"] == "auth_invalid" }
    failed = total - ready - auth_invalid
    fetch_state = if auth_invalid.positive?
                    "auth_invalid"
                  elsif total.zero?
                    "empty"
                  elsif ready == total
                    "ready"
                  elsif ready.positive?
                    "partial"
                  else
                    "failed"
                  end
    {
      "fetch_state" => fetch_state,
      "service_count" => total,
      "ready_count" => ready,
      "failed_count" => failed,
      "auth_invalid_count" => auth_invalid
    }
  end

  def operation_result(email, results)
    logged_in = File.file?(account_path(email))
    output = {
      "status" => logged_in ? "ok" : "error",
      "session_state" => logged_in ? "logged_in" : "expired",
      "email" => email,
      "remembered_on_router" => logged_in,
      "all_config" => all_config_path(email),
      "all_config_exists" => File.file?(all_config_path(email)),
      "services" => results
    }.merge(fetch_summary(results))
    unless logged_in
      output["error"] = "service_auth_invalid"
      output["message"] = "one or more service tokens are invalid; please log in again"
    end
    output
  end

  def discovered_status
    accounts = account_cache_paths.each_with_object([]) do |path, list|
      begin
        cache = JSON.parse(File.binread(path))
        email = cache["email"].to_s
        next if email.empty? || !cache["services"].is_a?(Array)

        list << {
          "email" => email,
          "updated_at" => cache["updated_at"],
          "service_count" => cache["services"].length,
          "all_config_exists" => File.file?(all_config_path(email))
        }
      rescue JSON::ParserError, SystemCallError, Error
        next
      end
    end.sort_by { |account| -account["updated_at"].to_i }

    return {"status" => "ok", "session_state" => "logged_out", "accounts" => []} if accounts.empty?

    status(accounts.first["email"]).merge("accounts" => accounts)
  end

  def with_cache_lock
    ensure_directories
    # Manual actions and cron must not race a logout or rewrite the same cache.
    File.open(ROOT, "r") do |lock|
      raise Error.new("busy", "Efan is busy") unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      yield
    end
  end

  def run(argv)
    command, argument = argv
    email = argument
    email = read_json("-")["email"] if argument == "-" && command != "login"
    result = case [command, argv.size]
             when ["status", 2] then status(email)
             when ["login", 2] then login(argument)
             when ["refresh", 2] then with_cache_lock { refresh(email) }
             when ["refresh-all", 1] then with_cache_lock { refresh_all }
             when ["logout", 2] then with_cache_lock { logout(email) }
             else raise Error.new("usage", "expected login REQUEST.json | refresh EMAIL | refresh-all | status EMAIL | logout EMAIL")
             end
    puts JSON.generate(result)
    0
  rescue Error => e
    puts JSON.generate("status" => "error", "error" => e.code, "message" => e.message)
    1
  rescue StandardError => e
    puts JSON.generate("status" => "error", "error" => "internal_error", "message" => e.class.name)
    1
  end
end

exit(OpenClashEfan.run(ARGV)) if $PROGRAM_NAME == __FILE__
