module Api
  module V1
    # GET /api/v1/me — the authenticated token's own account. Authorizing the owner
    # against itself (AccountPolicy#show? is always true for record == account) proves the
    # whole policy path works end-to-end through the API, reusing AccountPolicy verbatim.
    class MeController < BaseController
      def show
        authorize! current_account, to: :show?

        render json: { data: Api::V1::AccountSerializer.new(current_account).as_json }
      end
    end
  end
end
