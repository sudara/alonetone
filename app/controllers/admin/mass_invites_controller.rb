# frozen_string_literal: true

module Admin
  class MassInvitesController < Admin::BaseController
    def index
      @admin_title = 'Mass Invites'
      @pagy, @mass_invites = pagy(filtered_mass_invites)
    end

    def show
      @mass_invite = MassInvite.find_by!(token: params[:token])
      @admin_title = @mass_invite.name
      @pagy, @users = pagy(@mass_invite.users.with_deleted.with_preloads.order('mass_invite_signups.id DESC'))
      @same_ip_counts = same_ip_counts_for(@users)
    end

    def new
      @admin_title = 'New Mass Invite'
      @mass_invite = MassInvite.new
    end

    def create
      @mass_invite = MassInvite.new(mass_invite_params)
      if @mass_invite.save
        redirect_to admin_mass_invites_url(filter_by: 'active')
      else
        render :new
      end
    end

    def update
      MassInvite.where(token: params[:token]).update_all(**mass_invite_params)
      redirect_to admin_mass_invites_url(filter_by: 'active')
    end

    private

    def mass_invite_params
      params.require(:mass_invite).permit(:name, :token, :archived)
    end

    def filtered_mass_invites
      MassInvite.recent.where(archived: params[:filter_by] == 'archived')
    end
  end
end
