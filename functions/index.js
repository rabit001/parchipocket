'use strict';

// Stable Firebase Functions package entry point. Implementation is organized under src/.
module.exports = {
  ...require('./src/account_deletion'),
  ...require('./src/support'),
  ...require('./src/notifications'),
};
