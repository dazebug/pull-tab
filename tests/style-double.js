function inlineStyle() {
  const values = new Map();
  const priorities = new Map();
  return {
    getPropertyValue: name => values.get(name),
    getPropertyPriority: name => priorities.get(name) || '',
    setProperty(name, value, priority = '') {
      values.set(name, value);
      priorities.set(name, priority);
    },
  };
}
module.exports = { inlineStyle };
