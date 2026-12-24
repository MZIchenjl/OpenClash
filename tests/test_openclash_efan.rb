# frozen_string_literal: true

require "base64"
require "fileutils"
require "json"
require "minitest/autorun"
require "tmpdir"
require "yaml"
require "zlib"

TEST_ROOT = Dir.mktmpdir("openclash-efan-test-")
ENV["OPENCLASH_EFAN_ROOT"] = TEST_ROOT
ENV["OPENCLASH_EFAN_MIHOMO"] = "/usr/bin/true"
load File.expand_path("../luci-app-openclash/root/usr/share/openclash/openclash_efan.rb", __dir__)

class OpenClashEfanTest < Minitest::Test
  def test_api_requests_do_not_bypass_fake_ip_interception
    source = File.binread(File.expand_path("../luci-app-openclash/root/usr/share/openclash/openclash_efan.rb", __dir__))
    refute_match(/OPENCLASH_BYPASS_GID|gid:\s*65_?534/, source)
  end

  TEST_UUID = "00112233-4455-6677-8899-aabbccddeeff"
  TEST_PBK = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
  TEST_SID = "0123456789abcdef"

  def setup
    FileUtils.rm_rf(TEST_ROOT)
    FileUtils.mkdir_p(File.join(TEST_ROOT, "config"), mode: 0o700)
  end

  def teardown
    restore_http_request
  end

  def test_cache_names_are_stable_and_path_safe
    assert_equal File.join(TEST_ROOT, "efan-user+tag@example.com.json"),
                 OpenClashEfan.account_path(" User+Tag@Example.com ")
    assert_equal File.join(TEST_ROOT, "config", "efan-user@example.com-42.yaml"),
                 OpenClashEfan.config_path("user@example.com", 42)
    assert_raises(OpenClashEfan::Error) { OpenClashEfan.account_path("../../etc/passwd") }
  end

  def test_confirmed_rsa_chunk_and_zlib_decryption
    plaintext = fixture_source_yaml
    encrypted = encrypt_proxy(plaintext)
    assert_equal plaintext, OpenClashEfan.decrypt_proxy(encrypted)
  end

  def test_converter_sorts_hides_and_maps_x365_fields
    app = fixture_app_data([
      {"id" => 2, "name" => "Hidden", "show" => 0, "sort_order" => 1},
      {"id" => 1, "name" => "Visible", "show" => 1, "sort_order" => 2}
    ], {
      "Hidden" => [fixture_uri("hidden")],
      "Visible" => [fixture_uri("visible")]
    })
    output = YAML.safe_load(OpenClashEfan.convert_config(app, {"id" => 9, "service_name" => "Primary"}))

    assert_equal 1, output.fetch("proxies").length
    proxy = output.fetch("proxies").first
    assert_equal "Visible", proxy["name"]
    assert_equal "x365", proxy["type"]
    assert_equal "edge.example", proxy["server"]
    assert_equal "/visible", proxy["path"]
    assert_equal TEST_PBK, proxy.dig("reality-opts", "public-key")
    assert_equal true, proxy["udp"]
    assert_equal true, output["unified-delay"]
    assert_equal "http://www.gstatic.com/generate_204", output.dig("proxy-groups", 1, "url")
    assert_equal ["https://1.1.1.1/dns-query"], output.dig("dns", "nameserver")
    assert_equal "DOMAIN,api.efanapp.com,DIRECT", output.fetch("rules").first
  end

  def test_login_fetches_every_service_and_writes_independent_configs
    app = fixture_app_data([
      {"id" => 1, "name" => "Visible", "show" => 1, "sort_order" => 1}
    ], {"Visible" => [fixture_uri("one")]})
    calls = []
    stub_http_request do |method, path, options|
      calls << [method, path, options[:token]]
      if path == "/v1/login"
        data = {
          "code" => 0,
          "message" => "ok",
          "data" => {
            "token" => "unused-account-token",
            "user" => {},
            "my_services" => [
              service(101, "First", "service-token-a"),
              service(202, "Second", "service-token-b")
            ]
          }
        }
        OpenClashEfan::HttpResult.new(200, JSON.generate(data), 0)
      else
        user = {
          "created_at" => 1_734_500_000, "expired_at" => 1_800_000_000,
          "transfer_enable" => 8_589_934_592, "u" => 100, "d" => 200,
          "passwd" => "private-password", "subscribe_token" => "private-token", "uuid" => "private-uuid"
        }
        user["d"] = 400 if options[:token] == "service-token-b"
        OpenClashEfan::HttpResult.new(200, JSON.generate(app.merge("user" => user)), 0)
      end
    end

    request = File.join(TEST_ROOT, "login.json")
    File.open(request, "w", 0o600) { |file| file.write(JSON.generate("email" => "user@example.com", "password" => "not-persisted")) }
    result = OpenClashEfan.login(request)

    assert_equal ["POST", "/v1/login", nil], calls.first
    assert_equal [["GET", "/v1/app?flag=wassvpn", "service-token-a"],
                  ["GET", "/v1/app?flag=wassvpn", "service-token-b"]], calls.drop(1)
    assert_equal [101, 202], result.fetch("services").map { |item| item["id"] }
    assert_equal "logged_in", result["session_state"]
    assert_equal "ready", result["fetch_state"]
    assert_equal 2, result["ready_count"]
    assert File.file?(OpenClashEfan.config_path("user@example.com", 101))
    assert File.file?(OpenClashEfan.config_path("user@example.com", 202))
    assert File.file?(OpenClashEfan.all_config_path("user@example.com"))
    refute File.exist?(request)

    combined = YAML.safe_load(File.binread(OpenClashEfan.all_config_path("user@example.com")))
    assert_equal true, combined["unified-delay"]
    automatic = combined.fetch("proxy-groups").select { |group| group["type"] == "url-test" }
    assert_equal ["http://www.gstatic.com/generate_204"] * 2, automatic.map { |group| group["url"] }
    assert_equal "Efan Services", combined.fetch("proxy-groups").first.fetch("name")
    assert_equal ["Efan - First (101)", "Efan - Second (202)"],
                 combined.fetch("proxy-groups").first.fetch("proxies")
    assert_equal ["First / Visible", "Second / Visible"], combined.fetch("proxies").map { |proxy| proxy["name"] }
    assert_equal "DOMAIN,api.efanapp.com,DIRECT", combined.fetch("rules").first
    assert_equal "MATCH,Efan Services", combined.fetch("rules").last

    cache_text = File.binread(OpenClashEfan.account_path("user@example.com"))
    plans = result["services"].map { |item| item.fetch("plan") }
    assert_equal 1_734_500_000, plans.first["created_at"]
    assert_equal 1_800_000_000, plans.first["expired_at"]
    assert_equal 8_589_934_592, plans.first["total_bytes"]
    assert_equal [300, 500], plans.map { |plan| plan["used_bytes"] }
    assert_equal [8_589_934_292, 8_589_934_092], plans.map { |plan| plan["remaining_bytes"] }
    assert_equal result.dig("services", 0, "updated_at"), plans.first.fetch("fetched_at")
    status = OpenClashEfan.status("")
    assert_equal plans, status["services"].map { |item| item["plan"] }
    refute_includes cache_text, "private-"
    refute_match(/private-|service-token-/, JSON.generate([result, status]))
    assert_includes cache_text, "service-token-a"
    refute_includes cache_text, "not-persisted"
    assert_equal 0o600, File.stat(OpenClashEfan.account_path("user@example.com")).mode & 0o777
  end

  def test_plan_preserves_zero_and_distinguishes_missing_counters_from_overage
    counters = {"transfer_enable" => 256, "u" => 0, "d" => 0}
    unused = OpenClashEfan.plan_snapshot(counters)
    assert_equal 0, unused["used_bytes"]
    assert_equal 256, unused["remaining_bytes"]
    assert_equal 0, OpenClashEfan.plan_snapshot(counters.merge("u" => 270))["remaining_bytes"]
    incomplete = OpenClashEfan.plan_snapshot(counters.merge("d" => nil, "created_at" => -1))
    assert_nil incomplete["created_at"]
    assert_equal 256, incomplete["total_bytes"]
    assert_nil incomplete["used_bytes"]
    assert_nil incomplete["remaining_bytes"]
    invalid = OpenClashEfan.plan_snapshot(counters.merge("transfer_enable" => "unknown"))
    assert_nil invalid["total_bytes"]
    assert_nil invalid["remaining_bytes"]
  end

  def test_legacy_service_keeps_its_due_date_until_refresh
    write_cache
    item = OpenClashEfan.status("").fetch("services").first
    assert_equal "2030-01-01T00:00:00Z", item["next_due_date"]
    assert_nil item["plan"]
  end

  def test_deleted_config_is_not_shown_as_ready
    cached = service(101, "First", "service-token").merge("last_fetch_status" => "updated", "last_node_count" => 4)
    write_cache_for("user@example.com", [cached])
    result = OpenClashEfan.status("")
    assert_equal "not_fetched", result.dig("services", 0, "status")
    assert_nil result.dig("services", 0, "nodes")
    assert_equal 0, result["ready_count"]
  end

  def test_auth_failure_deletes_account_cache_but_preserves_yaml
    write_cache
    config = OpenClashEfan.config_path("user@example.com", 101)
    File.write(config, "last-known-good\n")
    stub_http_request do |_method, _path, _options|
      OpenClashEfan::HttpResult.new(401, "{}", 0)
    end

    result = OpenClashEfan.refresh("user@example.com")
    assert_equal "auth_invalid", result.fetch("services").first["status"]
    refute File.exist?(OpenClashEfan.account_path("user@example.com"))
    assert_equal "last-known-good\n", File.binread(config)
  end

  def test_incomplete_403_response_keeps_the_account_until_auth_failure_is_confirmed
    write_cache
    email = "user@example.com"
    exit_code = 28
    stub_http_request { OpenClashEfan::HttpResult.new(403, "", exit_code) }
    assert_equal "network_error", OpenClashEfan.refresh(email).dig("services", 0, "error")
    assert File.file?(OpenClashEfan.account_path(email))

    exit_code = 0
    assert_equal "expired", OpenClashEfan.refresh(email)["session_state"]
    refute File.exist?(OpenClashEfan.account_path(email))
  end

  def test_server_error_keeps_account_cache_and_yaml
    write_cache
    config = OpenClashEfan.config_path("user@example.com", 101)
    File.write(config, "last-known-good\n")
    stub_http_request do |_method, _path, _options|
      OpenClashEfan::HttpResult.new(503, "{}", 0)
    end

    result = OpenClashEfan.refresh("user@example.com")
    assert_equal "error", result.fetch("services").first["status"]
    assert_equal true, result.dig("services", 0, "config_exists")
    assert_equal "http_503", OpenClashEfan.status("").dig("services", 0, "error")
    assert File.exist?(OpenClashEfan.account_path("user@example.com"))
    assert_equal "last-known-good\n", File.binread(config)
  end

  def test_partial_refresh_preserves_previous_nodes_and_updates_the_combined_config
    email = "user@example.com"
    write_cache_for(email, [service(1, "One", "token-1"), service(2, "Two", "token-2")])
    servers = [{"id" => 1, "name" => "Visible", "show" => 1}]
    data = fixture_app_data(servers, {"Visible" => [fixture_uri("original")]})
    data["user"] = {"transfer_enable" => 2_000, "u" => 123, "d" => 456}
    stub_http_request { OpenClashEfan::HttpResult.new(200, JSON.generate(data), 0) }
    previous = OpenClashEfan.refresh(email).dig("services", 1, "plan")
    saved = File.binread(OpenClashEfan.config_path(email, 2))

    data = fixture_app_data(servers, {"Visible" => [fixture_uri("new")]})
    data["user"] = {"transfer_enable" => 2_000, "u" => 456, "d" => 789}
    stub_http_request do |_method, _path, options|
      if options[:token] == "token-1"
        OpenClashEfan::HttpResult.new(200, JSON.generate(data), 0)
      else
        OpenClashEfan::HttpResult.new(0, "", 28)
      end
    end
    result = OpenClashEfan.refresh(email)
    assert_equal "partial", result["fetch_state"]
    assert_equal 755, result.dig("services", 0, "plan", "remaining_bytes")
    assert_equal 1_421, previous["remaining_bytes"]
    assert_equal previous, result.dig("services", 1, "plan")
    assert_equal previous, OpenClashEfan.status(email).dig("services", 1, "plan")
    assert_equal "network_error", result.dig("services", 1, "error")
    assert_equal 1, result.dig("services", 1, "nodes")
    assert_equal saved, File.binread(OpenClashEfan.config_path(email, 2))
    combined = YAML.safe_load(File.binread(OpenClashEfan.all_config_path(email)))
    assert_equal ["/new", "/original"], combined["proxies"].map { |node| node["path"] }
  end

  def test_refresh_all_updates_every_remembered_account_without_exposing_identifiers
    write_cache_for("first@example.com", [service(101, "First A", "service-token-a"), service(102, "First B", "service-token-b")])
    write_cache_for("second@example.com", [service(201, "Second", "service-token-c")])
    app = fixture_app_data([
      {"id" => 1, "name" => "Visible", "show" => 1, "sort_order" => 1}
    ], {"Visible" => [fixture_uri("all")]})
    tokens = []
    stub_http_request do |_method, _path, options|
      tokens << options[:token]
      OpenClashEfan::HttpResult.new(200, JSON.generate(app), 0)
    end

    result = OpenClashEfan.refresh_all

    assert_equal "ok", result["status"]
    assert_equal "logged_in", result["session_state"]
    assert_equal 2, result["account_count"]
    assert_equal 3, result["service_count"]
    assert_equal 3, result["ready_count"]
    assert_equal %w[service-token-a service-token-b service-token-c], tokens
    refute_includes JSON.generate(result), "@"
    assert File.file?(OpenClashEfan.all_config_path("first@example.com"))
    assert File.file?(OpenClashEfan.all_config_path("second@example.com"))
  end

  def test_refresh_all_is_a_noop_without_remembered_accounts
    result = OpenClashEfan.refresh_all

    assert_equal "ok", result["status"]
    assert_equal "logged_out", result["session_state"]
    assert_equal 0, result["account_count"]
    assert_equal 0, result["service_count"]
  end

  def test_refresh_all_deletes_only_token_invalid_account_cache
    write_cache
    config = OpenClashEfan.config_path("user@example.com", 101)
    File.write(config, "last-known-good\n")
    stub_http_request do |_method, _path, _options|
      OpenClashEfan::HttpResult.new(401, "{}", 0)
    end

    result = OpenClashEfan.refresh_all

    assert_equal "error", result["status"]
    assert_equal "expired", result["session_state"]
    assert_equal "service_auth_invalid", result["error"]
    assert_equal 1, result["auth_invalid_count"]
    assert_equal 0, result["remaining_account_count"]
    refute_includes JSON.generate(result), "@"
    refute File.exist?(OpenClashEfan.account_path("user@example.com"))
    assert_equal "last-known-good\n", File.binread(config)
  end

  def test_logout_only_deletes_account_cache
    write_cache
    config = OpenClashEfan.config_path("user@example.com", 101)
    File.write(config, "cached\n")

    result = OpenClashEfan.logout("user@example.com")
    assert_equal true, result["account_cache_deleted"]
    assert_equal true, result["configs_preserved"]
    assert_equal "logged_out", result["session_state"]
    refute File.exist?(OpenClashEfan.account_path("user@example.com"))
    assert File.exist?(config)
  end

  def test_logout_cannot_race_a_refresh
    write_cache
    email = "user@example.com"
    OpenClashEfan.with_cache_lock do
      output, = capture_io { assert_equal 1, OpenClashEfan.run(["logout", email]) }
      assert_equal "busy", JSON.parse(output)["error"]
      assert File.file?(OpenClashEfan.account_path(email))
    end
    capture_io { assert_equal 0, OpenClashEfan.run(["logout", email]) }
    refute File.exist?(OpenClashEfan.account_path(email))
  end

  def test_empty_status_discovers_router_cached_account
    write_cache
    result = OpenClashEfan.status("")

    assert_equal "logged_in", result["session_state"]
    assert_equal "user@example.com", result["email"]
    assert_equal 1, result.fetch("accounts").length
    assert_equal true, result["remembered_on_router"]
  end

  def test_empty_status_reports_logged_out_without_cache
    result = OpenClashEfan.status("")

    assert_equal "ok", result["status"]
    assert_equal "logged_out", result["session_state"]
    assert_empty result["accounts"]
  end

  def test_mihomo_validation_is_required_before_replacement
    path = OpenClashEfan.all_config_path("user@example.com")
    File.write(path, "last-known-good")
    ENV["OPENCLASH_EFAN_MIHOMO"] = "/usr/bin/false"

    error = assert_raises(OpenClashEfan::Error) do
      OpenClashEfan.write_config(path, "proxies: []\n")
    end
    assert_equal "mihomo_validation_failed", error.code
    assert_equal "last-known-good", File.read(path)
    assert_empty Dir.glob("#{path}.tmp.*")
  ensure
    ENV["OPENCLASH_EFAN_MIHOMO"] = "/usr/bin/true"
  end

  private

  def fixture_uri(path)
    "x365://#{TEST_UUID}@edge.example:443?path=%2F#{path}&host=authority.example&sni=reality.example&pbk=#{TEST_PBK}&sid=#{TEST_SID}"
  end

  def fixture_source_yaml(proxies = {"Visible" => [fixture_uri("fixture")]})
    YAML.dump(
      "port" => 7897,
      "direct_domain" => ["direct.example"],
      "proxy_domain" => ["proxy.example"],
      "domain_resolver" => ["h3://1.1.1.1/dns-query", "https://1.1.1.1/dns-query"],
      "local_dns" => ["1.1.1.1"],
      "proxies" => proxies
    )
  end

  def fixture_app_data(servers, proxies)
    {"proxy" => encrypt_proxy(fixture_source_yaml(proxies)), "servers" => servers, "user" => {}}
  end

  def encrypt_proxy(plaintext)
    compressed = Zlib::Deflate.deflate(plaintext)
    encrypted = compressed.bytes.each_slice(245).map do |chunk|
      OpenClashEfan.private_key.public_encrypt(chunk.pack("C*"), OpenSSL::PKey::RSA::PKCS1_PADDING)
    end.join
    Base64.strict_encode64(encrypted)
  end

  def service(id, name, token)
    {"id" => id, "domain" => "", "status" => "Active", "service_name" => name,
     "next_due_date" => "2030-01-01T00:00:00Z", "access_token" => token}
  end

  def write_cache
    write_cache_for("user@example.com", [service(101, "First", "service-token-a")])
  end

  def write_cache_for(email, services)
    cache = {"schema" => 1, "email" => email, "services" => services, "updated_at" => 1}
    OpenClashEfan.atomic_write(OpenClashEfan.account_path(email), JSON.pretty_generate(cache) + "\n")
  end

  def stub_http_request(&block)
    @original_http_request ||= OpenClashEfan.method(:http_request)
    OpenClashEfan.define_singleton_method(:http_request) do |method, path, body: nil, token: nil|
      block.call(method, path, {body: body, token: token})
    end
  end

  def restore_http_request
    return unless @original_http_request

    original = @original_http_request
    OpenClashEfan.define_singleton_method(:http_request) do |*args, **kwargs|
      original.call(*args, **kwargs)
    end
    @original_http_request = nil
  end
end

Minitest.after_run { FileUtils.rm_rf(TEST_ROOT) }
