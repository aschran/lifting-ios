# Small App Store Connect API client, standard library only.
#   ruby scripts/asc.rb mask                  hide account holder names from the public build log
#   ruby scripts/asc.rb signing               count certificates and list app capabilities
#   ruby scripts/asc.rb wait BUILD_NUMBER     wait until Apple has processed the build
# Needs ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID. Never print raw API responses: they can
# contain names and email addresses.
require "json"
require "net/http"
require "openssl"

BUNDLE_ID = "com.schran.lifting"

def base64url(data) = [data].pack("m0").tr("+/", "-_").delete("=")

def token
  key = OpenSSL::PKey.read(File.read(ENV.fetch("ASC_KEY_PATH")))
  now = Time.now.to_i
  header = { alg: "ES256", kid: ENV.fetch("ASC_KEY_ID"), typ: "JWT" }
  claims = { iss: ENV.fetch("ASC_ISSUER_ID"), iat: now, exp: now + 600, aud: "appstoreconnect-v1" }
  input = [header, claims].map { |part| base64url(JSON.generate(part)) }.join(".")
  r, s = OpenSSL::ASN1.decode(key.sign("SHA256", input)).value.map { |i| i.value.to_s(2).rjust(32, "\0") }
  "#{input}.#{base64url(r + s)}"
end

def get(path, params = {})
  uri = URI("https://api.appstoreconnect.apple.com/v1/#{path}")
  uri.query = URI.encode_www_form(params) unless params.empty?
  response = Net::HTTP.get_response(uri, { "Authorization" => "Bearer #{token}" })
  return JSON.parse(response.body).fetch("data") if response.is_a?(Net::HTTPSuccess)

  codes = (JSON.parse(response.body)["errors"].map { |e| e["code"] } rescue [])
  abort "App Store Connect returned #{response.code} for #{path} #{codes.join(", ")}"
end

case ARGV[0]
when "mask"
  users = get("users", "limit" => 200).map { |u| u["attributes"] }
  abort "No account users returned, so names cannot be hidden" if users.empty?
  users.flat_map { |u| u.values_at("firstName", "lastName", "username") }
       .compact.map(&:strip).reject { |v| v.length < 3 }.uniq
       .each { |v| puts "::add-mask::#{v}" }
  puts "API key works. Account names are hidden from this log."
when "signing"
  # Types and counts only: certificate names contain the holder's name.
  types = get("certificates", "limit" => 200).map { |c| c.dig("attributes", "certificateType") }
  puts "Certificates: #{types.tally.map { |type, n| "#{type} x#{n}" }.sort.join(", ")}"
  get("bundleIds", "filter[identifier]" => BUNDLE_ID, "limit" => 200).each do |id|
    capabilities = get("bundleIds/#{id["id"]}/bundleIdCapabilities")
    puts "#{id.dig("attributes", "identifier")}: " +
         capabilities.map { |c| c.dig("attributes", "capabilityType") }.sort.join(", ")
  end
when "wait"
  build = ARGV.fetch(1)
  app = get("apps", "filter[bundleId]" => BUNDLE_ID).find { |a| a.dig("attributes", "bundleId") == BUNDLE_ID }
  abort "No app record for #{BUNDLE_ID}" unless app
  deadline = Time.now + 30 * 60
  loop do
    found = get("builds", "filter[app]" => app["id"], "filter[version]" => build).first
    state = found ? found.dig("attributes", "processingState") : "not listed yet"
    puts "Build #{build}: #{state}"
    $stdout.flush
    exit 0 if state == "VALID"
    abort "Apple rejected the build" if %w[FAILED INVALID].include?(state)
    abort "Still processing after 30 minutes. Check App Store Connect." if Time.now > deadline
    sleep 30
  end
else
  abort "usage: asc.rb mask | signing | wait BUILD_NUMBER"
end
