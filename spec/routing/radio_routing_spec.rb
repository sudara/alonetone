require "rails_helper"

RSpec.describe "radio routes", type: :routing do
  it "routes a channel and a page size" do
    expect(get: "/radio/popular/20").to route_to("assets#radio", source: "popular", items: "20")
  end

  it "does not route a format suffix" do
    expect(get: "/radio/popular.xml").not_to be_routable
    expect(get: "/radio/latest/2.5").not_to be_routable
  end
end
