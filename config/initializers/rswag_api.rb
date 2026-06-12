Rswag::Api.configure do |c|
  # Root folder the middleware serves OpenAPI documents from. Must match
  # config.openapi_root in spec/swagger_helper.rb so the generated and served files
  # are the same. NOTE: the public mount is constrained in config/routes.rb so only
  # the versioned spec(s) under here are reachable — keep swagger/ a PUBLISH directory,
  # never a working one (a stray .yaml/.json/.txt dropped here would otherwise be served).
  c.openapi_root = Rails.root.join("swagger").to_s

  # Rewrite `servers` at serve time to the host the docs were actually fetched from,
  # so the public document (and the UI's "Try it out") targets the real origin instead
  # of the baked-in dev URL from swagger_helper.rb. (security L1)
  c.swagger_filter = lambda do |swagger, env|
    request = Rack::Request.new(env)
    swagger["servers"] = [ { "url" => "#{request.scheme}://#{request.host_with_port}" } ]
  end
end
