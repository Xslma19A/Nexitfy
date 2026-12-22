import React from "react";

import { MARKETPLACE_VERSION } from "../../../constants";

function UpdateModal(): React.ReactElement {
  return (
    <div id="marketplace-update-container">
      <div id="marketplace-update-description">
        <h4>Marketplace catalog is frozen in this Nexitfy build.</h4>
        <p>
          The themes, extensions, apps, and snippets in this build stay fixed. New upstream Marketplace entries
          will not be fetched automatically.
        </p>
        <p>Catalog version: {MARKETPLACE_VERSION}</p>
      </div>
    </div>
  );
}

export default UpdateModal;
