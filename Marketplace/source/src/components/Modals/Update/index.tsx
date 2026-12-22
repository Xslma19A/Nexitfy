import React from "react";

import { MARKETPLACE_VERSION } from "../../../constants";

function UpdateModal(): React.ReactElement {
  return (
    <div id="marketplace-update-container">
      <div id="marketplace-update-description">
        <h4>Nexitfy Marketplace v{MARKETPLACE_VERSION}</h4>
        <p>
          Marketplace is released and updated independently from the Nexitfy CLI. Its bundled catalog remains a
          reviewed snapshot and does not fetch new repository listings automatically.
        </p>
        <p>To install or update Marketplace on Windows, run this in PowerShell:</p>
        <pre>
          <code>irm https://raw.githubusercontent.com/Xslma19A/Nexitfy/main/Marketplace/source/resources/install.ps1 | iex</code>
        </pre>
        <p>Update the Nexitfy CLI separately by running: <code>nexitfy update</code>.</p>
      </div>
    </div>
  );
}

export default UpdateModal;
