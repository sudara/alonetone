require "rails_helper"

RSpec.describe 'users', type: :feature, js: true do
  it 'renders users/edit' do
    logged_in(:jamie_kiesl) do
      visit '/users/jamiek/edit'
      page.percy_snapshot('Edit Profile')
    end
  end

  it 'lets a user delete their account with their password' do
    logged_in(:jamie_kiesl) do
      visit '/users/jamiek/edit'

      within '.edit_profile_delete_your_account' do
        fill_in 'password', with: 'test'
        accept_confirm { click_button 'Delete my account' }
      end

      expect(page).to have_content('Your account is deleted')
      expect(page).to have_css('#login_form')
      expect(User.find_by(login: 'jamiek')).to be_nil
    end
  end

  it 'renders user home' do
    visit '/henri_willig'
    page.percy_snapshot('Profile')
  end
end
