require "rails_helper"

RSpec.describe "Password recovery", type: :feature, js: true do
  it "lets a musician follow the emailed link and sign in with their new password" do
    user = users(:arthur)
    visit login_path
    click_link "Forgot Your Password?"

    perform_enqueued_jobs do
      within "#reset-password" do
        fill_in "email", with: user.email
        find("input[type=submit]").click
      end
      expect(page).to have_content("Check your email and click the link to reset your password!")
    end

    visit URI(last_email.body.decoded[%r{https?://\S+/password_resets/\S+}]).request_uri
    within ".password_reset" do
      fill_in "user[password]", with: "a brand new password"
      fill_in "user[password_confirmation]", with: "a brand new password"
      click_button "Reset my password"
    end

    expect(page).to have_current_path(login_path)
    expect(page).to have_content("Password updated! Log in with your new password.")
    expect(page).to have_no_css(".user_dropdown")
    within "#login_form" do
      fill_in "user_session[login]", with: user.login
      fill_in "user_session[password]", with: "a brand new password"
      click_button "Come on in..."
    end
    expect(page).to have_css(".user_dropdown")
  end
end
